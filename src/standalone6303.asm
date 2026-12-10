        .module torchdiag_v170
        .hd6303
        .area CODE (ABS)
        .org 0xC000

        ; --- TorchDiagROM v1.7.0 colour configuration ---
        ; Physical palette uses inverted RGB332 (see video.c).
        ; Colour 0 = background; colour 3 = font renderer foreground.
        ; Green $41 -> RGB #B6FFAA in the emulator's RGB332 conversion.
PAL_BACKGROUND .equ 0xFF       ; black
PAL_TEXT       .equ 0x41       ; pale mint green
PAL_YELLOW     .equ 0x03       ; colour 2, inverted RGB332
PAL_EARLY      .equ 0x41       ; same mint green as text
PAL_BLUE       .equ 0xB4       ; inverted RGB332: blue (RGB #4949FF)
PAL_RED        .equ 0x1F       ; inverted RGB332: red


; TorchDiagROM v1.7.0 candidate: VRAM test, beeps, 68010 VRAM bootstrap.
; ROM payload layout: D000-E7FF host code, E800-EAFF font, EB00-EB0B vectors.
; Releases the 68010 after VRAM PASS; the 68010 then tests main DRAM. This is
; destructive to video RAM and main RAM; validate in emulator first.
;
; 6303 VRAM window $4000..$BFFF maps 32K bank 0 or 1,
; chosen by port 1 output-latch bit 2 (P1.2).
; We deliberately exclude $BFFF: emulator has a Caretaker-specific
; VRAM decay model on repeated reads of this address.
;
; Direct-page HD6303 internal RAM used here:
; $80 bank, $81 failure flag, $82:$83 failed SP address,
; $84 actual, $85 expected, $86:$87 scratch address, $88 mode.
; $89:$8A VRAM destination, $8B:$8C ROM source; $8E page count.
; $8D last observed 68010 progress counter (VRAM physical $0302).
;
; Speaker uses P2.1 DDR and timer output compare exactly as v0.0.2.

reset:
        sei

        ldaa    #0x1A
        staa    *0x02           ; P1 latch, 68010 held in reset, bank 0
        ldaa    #0xFE
        staa    *0x00           ; P1 DDR
        ldaa    #0x1A
        staa    *0x02

        ; Match original Caretaker P2 / timer initialisation.
        .byte   0x7F,0x00,0x03  ; CLR $0003 (extended)
        ldaa    #0x12
        staa    *0x01           ; P2.1 and P2.4 outputs
        .byte   0x7F,0x00,0x03  ; CLR $0003 (extended)
        ldaa    #0x02
        staa    *0x08           ; Timer control, match Caretaker

        ; v1.7.0: earliest visual checkpoint, no RAM or stack required.
        ; All sixteen physical palette entries are identical, even with random VRAM.
        ldaa    #PAL_EARLY
        ldx     #0x0500
early_palette_next:
        staa    0,x
        inx
        cpx     #0x0510
        bne     early_palette_next
        ldx     #crtc_values
        clrb
boot_crtc_next:
        stab    0x0400
        ldaa    0,x
        staa    0x0401
        inx
        incb
        cmpb    #0x10
        bne     boot_crtc_next

        ; v1.1.2: no stack, subroutine calls or RAM scratch until POST passes.
        ; Test all 128 internal RAM bytes, including the future stack.
        ldab    #0x00
        ldx     #0x0080
ir_fill0:
        stab    0,x
        inx
        cpx     #0x0100
        bne     ir_fill0
        ldx     #0x0080
ir_check0:
        cmpb    0,x
        beq     ir_ok0
        jmp     intram_failed
ir_ok0:
        inx
        cpx     #0x0100
        bne     ir_check0
        ldab    #0xFF
        ldx     #0x0080
ir_fill1:
        stab    0,x
        inx
        cpx     #0x0100
        bne     ir_fill1
        ldx     #0x0080
ir_check1:
        cmpb    0,x
        beq     ir_ok1
        jmp     intram_failed
ir_ok1:
        inx
        cpx     #0x0100
        bne     ir_check1
        ldab    #0x55
        ldx     #0x0080
ir_fill2:
        stab    0,x
        inx
        cpx     #0x0100
        bne     ir_fill2
        ldx     #0x0080
ir_check2:
        cmpb    0,x
        beq     ir_ok2
        jmp     intram_failed
ir_ok2:
        inx
        cpx     #0x0100
        bne     ir_check2
        ldab    #0xAA
        ldx     #0x0080
ir_fill3:
        stab    0,x
        inx
        cpx     #0x0100
        bne     ir_fill3
        ldx     #0x0080
ir_check3:
        cmpb    0,x
        beq     ir_ok3
        jmp     intram_failed
ir_ok3:
        inx
        cpx     #0x0100
        bne     ir_check3
        ; Unique address-dependent pattern (and its complement).
        ldx     #0x0080
        ldaa    #0x80
ir_addr_fill0:
        staa    0,x
        inca
        inx
        cpx     #0x0100
        bne     ir_addr_fill0
        ldx     #0x0080
        ldaa    #0x80
ir_addr_check0:
        cmpa    0,x
        beq     ir_addr_ok0
        jmp     intram_failed
ir_addr_ok0:
        inca
        inx
        cpx     #0x0100
        bne     ir_addr_check0
        ; Unique address-dependent pattern (and its complement).
        ldx     #0x0080
        ldaa    #0x7F
ir_addr_fill1:
        staa    0,x
        deca
        inx
        cpx     #0x0100
        bne     ir_addr_fill1
        ldx     #0x0080
        ldaa    #0x7F
ir_addr_check1:
        cmpa    0,x
        beq     ir_addr_ok1
        jmp     intram_failed
ir_addr_ok1:
        deca
        inx
        cpx     #0x0100
        bne     ir_addr_check1
        ; Only now is it safe to use internal RAM for stack and variables.
        lds     #0x00A9

        ; v1.1.2: ONE short chirp announces internal RAM PASS.
        ; Leave an unmistakable gap before starting the VRAM tests.
        jsr     chirp
        jsr     long_gap

        .byte   0x7F,0x00,0x81  ; CLR $0081 (extended)           ; Failure flag = 0
        .byte   0x7F,0x00,0x80  ; CLR $0080 (extended)           ; Bank 0

        ; Run full test on bank 0.
        jsr     test_bank
        .byte   0x7D,0x00,0x81  ; TST $0081 (extended)
        bne     failed

        ; Leave bank 0 filled with A5; later verify bank independence.
        ldab    #0xA5
        jsr     fill_bank

        ldaa    #0x01
        staa    *0x80           ; Bank 1
        ldaa    #0x1E
        staa    *0x02           ; Bank 1; P1.3 remains set (host reset)
        jsr     test_bank
        .byte   0x7D,0x00,0x81  ; TST $0081 (extended)
        bne     failed

        ; Leave bank 1 with 5A, distinctly different from bank 0.
        ldab    #0x5A
        jsr     fill_bank
        jsr     verify_bank
        .byte   0x7D,0x00,0x81  ; TST $0081 (extended)
        bne     failed

        ; Go back and verify bank 0 was not affected by bank 1.
        .byte   0x7F,0x00,0x80  ; CLR $0080 (extended)
        ldaa    #0x1A
        staa    *0x02
        ldab    #0xA5
        jsr     verify_bank
        .byte   0x7D,0x00,0x81  ; TST $0081 (extended)
        bne     failed

passed:
        jmp     stage2

failed:
        ; LONG, SHORT, repeat = VRAM FAIL (distinct from internal RAM).
        ; Does NOT attempt to release the 68010.
        ldaa    #PAL_RED
        jsr     solid_palette
vram_fail_loop:
        jsr     long_chirp
        jsr     short_gap
        jsr     chirp
        jsr     long_gap
        bra     vram_fail_loop

; All VRAM tests have passed. Announce that fact ONCE, independently of
; whether the host CPU can start. The 6303 is still running from EPROM.
stage2:
        ldaa    #PAL_BLUE
        jsr     solid_palette
        jsr     chirp
        jsr     long_gap

        jsr     video_post      ; one-shot visual tests, host still held reset
        ldaa    #PAL_BLUE
        jsr     solid_palette

        ; Clear display VRAM BEFORE installing 68010 code.
        ; This is destructive but safe here: the 6303 executes from EPROM.
        ; Never clear VRAM after the 68010 has been released!
        ldaa    #0x1A              ; bank 0, host held reset
        staa    *0x02
        ldab    #0x00
        jsr     fill_bank          ; $4000..$BFFE bank 0
        ldaa    #0x1E              ; bank 1, host held reset
        staa    *0x02
        ldab    #0x00
        jsr     fill_bank          ; $4000..$BFFE bank 1
        ldaa    #0x1A              ; return to bank 0
        staa    *0x02

        ; Clear both mailbox bytes before 68010 release.
        ; $4300: alive ACK ($A5), $4301: RAM status.
        clra
        staa    0x4300
        staa    0x4301
        staa    0x4302          ; 68010 progress heartbeat
        staa    0x4303          ; execution stage mailbox

        ; Copy 68010 executable code into tested bank-1 VRAM $8000-$97FF.
        ; The code is not loaded into the active visible text rows.
        ldaa    #0x1E              ; select bank 1, hold host reset
        staa    *0x02
        ldx     #0xD000            ; ROM source: assembled 68010 code
        stx     *0x8B
        ldx     #0x4000            ; bank 1 window -> physical $8000
        stx     *0x89
        ldaa    #0x18              ; 24 pages = 6144 bytes
        staa    *0x8E
        jsr     copy_pages

        ldx     #0xD000
        stx     *0x8B
        ldx     #0x4000
        stx     *0x89
        ldaa    #0x18
        staa    *0x8E
        jsr     verify_pages

        ; Original Torch font: 95 glyphs * 8 bytes = 760 bytes.
        ; Copy padded 768 bytes to physical VRAM $F800-$FAFF.
        ldx     #0xE800
        stx     *0x8B
        ldx     #0xB800
        stx     *0x89
        ldaa    #0x03
        staa    *0x8E
        jsr     copy_pages
        ldx     #0xE800
        stx     *0x8B
        ldx     #0xB800
        stx     *0x89
        ldaa    #0x03
        staa    *0x8E
        jsr     verify_pages

        ; Reset vectors must be visible to the 68010 at physical $0000.
        ; Copy 12 bytes from ROM $EB00 into bank-0 VRAM $0000..$000B.
        ldaa    #0x1A              ; bank 0, host STILL held reset
        staa    *0x02
        ldx     #0xEB00
        stx     *0x8B
        ldx     #0x4000
        stx     *0x89
        ldab    #0x0C
        jsr     copy_bytes
        ldx     #0xEB00
        stx     *0x8B
        ldx     #0x4000
        stx     *0x89
        ldab    #0x0C
        jsr     verify_bytes

        ; Tell emulator to expose the VRAM framebuffer in dark-blue mode.
        ; This is an existing Caretaker mailbox behaviour in triplex.c;
        ; it is not a C-side fake character or graphics injection.
        ; It is emulator-specific: on physical hardware we'll initialise
        ; the CRTC and palette separately before expecting visible text.
        ldaa    #0x0F
        staa    0x43F0
        ldaa    0x43F0          ; emulator switches to framebuffer mode on READ

        ; Passive ACIA status sample (no reset, data read or transmission).
        ldaa    0x0200
        staa    0x4339          ; physical $0339, diagnostic mailbox

        ; P1.3 1 -> 0 releases the 68010, bank remains zero.
        ldaa    #0x12
        staa    *0x02

        ; Wait for the 68010 to write $A5 into VRAM physical $0300.
        ; Bounded polling: if no response, we still have the 6303/beeper.
        ldx     #0xFFFF
wait_host:
        ldaa    0x4300
        cmpa    #0xA5
        beq     host_ack
        dex
        bne     wait_host

host_timeout:
        ldaa    #PAL_RED
        jsr     solid_palette
host_timeout_loop:
        ; LONG, SHORT, SHORT = 68010 has not acknowledged.
        ; Loop final stage only (VRAM PASS chirps were played once).
        jsr     long_chirp
        jsr     short_gap
        jsr     chirp
        jsr     short_gap
        jsr     chirp
        jsr     long_gap
        bra     host_timeout_loop

host_ack:
        ; Host acknowledged: reveal normal text and announce once.
        jsr     text_palette
        jsr     chirp
        jsr     long_gap

        ; One fourth success beep per boot; every completed host sweep
        ; receives a pause acknowledgement from the SP.
        clra
        staa    *0x8F           ; fourth success chirp has not occurred
ram_wait_restart:
        ldaa    0x4302
        staa    *0x8D
        ldx     #0xFFFF
wait_ram:
        ldaa    0x4301
        cmpa    #0x5A
        beq     ram_pass
        cmpa    #0xE1
        beq     ram_data_fail
        cmpa    #0xE2
        beq     ram_bus_fail
        cmpa    #0xE4           ; unexpected, unrecoverable host exception
        beq     ram_fatal_bus
        ldaa    0x4302
        cmpa    *0x8D
        beq     ram_no_progress
        staa    *0x8D
        ldx     #0xFFFF
        bra     wait_ram
ram_no_progress:
        dex
        bne     wait_ram
        jmp     ram_timeout
ram_pass:
        ldaa    *0x8F
        bne     ram_pause
        ldaa    #1
        staa    *0x8F
        jsr     chirp
        bra     ram_pause
ram_data_fail:
        ; One LL sequence per failed sweep. Further failures will sound
        ; on the next sweep, not trap the diagnostic in a beep loop.
        jsr     long_chirp
        jsr     short_gap
        jsr     long_chirp
        bra     ram_pause
ram_bus_fail:
        jsr     bus_beep
        bra     ram_pause
ram_fatal_bus:
        jsr     bus_beep
        jsr     long_gap
        bra     ram_fatal_bus
bus_beep:
        jsr     long_chirp
        jsr     short_gap
        jsr     long_chirp
        jsr     short_gap
        jsr     chirp
        rts
ram_pause:
        ; ICF is latched by CRTC VSYNC. Discard stale capture, then wait
        ; for 100 new frames (~2 s at 50 Hz), keeping finished display.
        ; Bounded polling avoids a permanent hang if VSYNC is absent.
        ldaa    *0x08
        ldaa    *0x0D
        ldaa    *0x0E
        ldab    #100
pause_frame:
        ldx     #0xFFFF
pause_wait:
        ldaa    *0x08
        bita    #0x80
        bne     pause_edge
        dex
        bne     pause_wait
        ; If the video timing fails, fall back to timer-based quiet gaps.
        jsr     long_gap
        jsr     long_gap
        jsr     long_gap
        jsr     long_gap
        bra     pause_done
pause_edge:
        ldaa    *0x0D
        ldaa    *0x0E
        decb
        bne     pause_frame
pause_done:
        jsr     text_palette    ; restore known palette before next sweep
        clra
        staa    0x4301           ; release host into next sweep
        jmp     ram_wait_restart

ram_timeout:
        ; Distinguish execution-region timeouts
        ; with a solid palette colour if the CPU cannot continue at all.
        ldaa    0x4303
        beq     ram_timeout_loop
        cmpa    #4
        bhs     exec_timeout_limpet
        ldaa    #0x1C           ; magenta: main execution test stalled
        bra     exec_timeout_colour
exec_timeout_limpet:
        ldaa    #0xE0           ; cyan: Limpet execution test stalled
exec_timeout_colour:
        jsr     solid_palette
ram_timeout_loop:
        ; THREE long beeps = 68010 acknowledged but never finished RAM test.
        jsr     long_chirp
        jsr     short_gap
        jsr     long_chirp
        jsr     short_gap
        jsr     long_chirp
        jsr     long_gap
        bra     ram_timeout_loop

; ROM->VRAM copy: *$8B ROM source, *$89 window destination,
; *$8E page count, selected bank is already set. 6303 executes ROM.
copy_pages:
copy_page:
        ldab    #0x00            ; 256 iterations
        jsr     copy_bytes
        ldaa    *0x8E
        deca
        staa    *0x8E
        bne     copy_page
        rts

verify_pages:
verify_page:
        ldab    #0x00            ; 256 iterations
        jsr     verify_bytes
        ldaa    *0x8E
        deca
        staa    *0x8E
        bne     verify_page
        rts

copy_bytes:
copy_byte:
        ldx     *0x8B
        ldaa    0,x
        inx
        stx     *0x8B
        ldx     *0x89
        staa    0,x
        inx
        stx     *0x89
        decb
        bne     copy_byte
        rts

verify_bytes:
verify_byte:
        ldx     *0x8B
        ldaa    0,x
        inx
        stx     *0x8B
        ldx     *0x89
        cmpa    0,x
        bne     verify_bad
        inx
        stx     *0x89
        decb
        bne     verify_byte
        rts
verify_bad:
        jmp     host_timeout     ; copied program/font/vector mismatch

; Test the selected 32K VRAM bank.
; Four byte patterns across the entire bank, then two address patterns.
test_bank:
        ldab    #0x00
        jsr     run_pattern
        .byte   0x7D,0x00,0x81  ; TST $0081 (extended)
        bne     tb_done
        ldab    #0xFF
        jsr     run_pattern
        .byte   0x7D,0x00,0x81  ; TST $0081 (extended)
        bne     tb_done
        ldab    #0x55
        jsr     run_pattern
        .byte   0x7D,0x00,0x81  ; TST $0081 (extended)
        bne     tb_done
        ldab    #0xAA
        jsr     run_pattern
        .byte   0x7D,0x00,0x81  ; TST $0081 (extended)
        bne     tb_done

        .byte   0x7F,0x00,0x88  ; CLR $0088 (extended)           ; Address high byte
        jsr     address_pattern
        .byte   0x7D,0x00,0x81  ; TST $0081 (extended)
        bne     tb_done
        ldaa    #0x01
        staa    *0x88           ; Address low byte
        jsr     address_pattern
tb_done:
        rts

; B contains pattern, X points to current 6303 window address.
run_pattern:
        jsr     fill_bank
        jsr     verify_bank
        rts

; Fill $4000..$BFFE inclusive; do NOT touch $BFFF.
fill_bank:
        ldx     #0x4000
fb_loop:
        stab    0,x
        inx
        cpx     #0xBFFF
        bne     fb_loop
        rts

verify_bank:
        ldx     #0x4000
vb_loop:
        cmpb    0,x
        bne     data_failure
        inx
        cpx     #0xBFFF
        bne     vb_loop
        rts

data_failure:
        stx     *0x82
        stab    *0x85           ; expected
        ldaa    0,x
        staa    *0x84           ; actual
        ldaa    #0x01
        staa    *0x81
        rts

; Write the byte of the WINDOW ADDRESS to every location, then check
; the full bank. Mode $88: 0 => high address byte, 1 => low byte.
; Two different patterns help reveal address decoder aliasing.
address_pattern:
        ldx     #0x4000
ap_fill:
        stx     *0x86
        ldaa    *0x86
        .byte   0x7D,0x00,0x88  ; TST $0088 (extended)
        beq     ap_fill_store
        ldaa    *0x87
ap_fill_store:
        staa    0,x
        inx
        cpx     #0xBFFF
        bne     ap_fill

        ldx     #0x4000
ap_verify:
        stx     *0x86
        ldaa    *0x86
        .byte   0x7D,0x00,0x88  ; TST $0088 (extended)
        beq     ap_compare
        ldaa    *0x87
ap_compare:
        cmpa    0,x
        bne     address_failure
        inx
        cpx     #0xBFFF
        bne     ap_verify
        rts

address_failure:
        stx     *0x82
        staa    *0x85           ; expected address-dependent byte
        ldaa    0,x
        staa    *0x84           ; actual
        ldaa    #0x01
        staa    *0x81
        rts

; --------------------------------------------------------------------
; Initial HD6845 CRTC timing, captured from original Caretaker.
; solid_palette uses the stack only after internal RAM passes.
; 6303 $0400 = register select, $0401 = register data.
; The first Caretaker pass uses R1=$5A and R2=$67; it then changes
; those to R1=$5C and R2=$68. Use the settled timing here.
; R12/R13 and R14/R15 are CRTC address units, not VRAM byte offsets.
; Keep all sixteen writes in the original order, including cursor regs.
; --------------------------------------------------------------------
solid_palette:
        ldx     #0x0500
solid_palette_next:
        staa    0,x
        inx
        cpx     #0x0510
        bne     solid_palette_next
        rts

; Repeat the four logical colours in every group of four physical entries.
; Low-two-bit addressing is a hypothesis to verify on the real board.
text_palette:
        ldaa    #PAL_BACKGROUND
        staa    0x0500
        staa    0x0504
        staa    0x0508
        staa    0x050C
        ldaa    #PAL_RED
        staa    0x0501
        staa    0x0505
        staa    0x0509
        staa    0x050D
        ldaa    #PAL_YELLOW
        staa    0x0502
        staa    0x0506
        staa    0x050A
        staa    0x050E
        ldaa    #PAL_TEXT
        staa    0x0503
        staa    0x0507
        staa    0x050B
        staa    0x050F
        rts

crtc_values:
        .byte   0x7F            ; R0  Horizontal total
        .byte   0x5C            ; R1  Horizontal displayed (settled)
        .byte   0x68            ; R2  Horizontal sync position (settled)
        .byte   0x4C            ; R3  Sync widths
        .byte   0x26            ; R4  Vertical total
        .byte   0x00            ; R5  Vertical total adjust
        .byte   0x20            ; R6  Vertical displayed (32 rows)
        .byte   0x22            ; R7  Vertical sync position
        .byte   0x04            ; R8  Mode / interlace / skew
        .byte   0x07            ; R9  Maximum raster address (8 scanlines)
        .byte   0x20            ; R10 Cursor disabled (mode bits 01)
        .byte   0x00            ; R11 Cursor end
        .byte   0x00            ; R12 Display start high
        .byte   0x01            ; R13 Display start low
        .byte   0x00            ; R14 Cursor high
        .byte   0x01            ; R15 Cursor low

; One-shot visual POST. P1.5/6 select VMODE (00,01,10,11).
; P1.3 remains asserted throughout; no host program has been copied yet.
; Scratch $90 mode base, $91 pattern type, $92 bank count,
; $93:$94 pointer, $95:$96 palette destination. Stack starts at $A9;
; deepest new nesting <= 10 bytes.
; CRTC interlace settings are experimental; normal timing restored verbatim.
video_post:
        ldaa    #0x1A
        staa    *0x02
        staa    *0x90
        jsr     video_timing
        ; Solid colours independent of pixel values, all physical entries.
        ldaa    #PAL_RED
        jsr     solid_palette
        jsr     video_hold
        ldaa    #0xE3           ; full green, inverted RGB332
        jsr     solid_palette
        jsr     video_hold
        ldaa    #0xFC           ; full blue
        jsr     solid_palette
        jsr     video_hold
        clra                    ; full white
        jsr     solid_palette
        jsr     video_hold
        ; Mode 0: four vertical bars, repeated in each 256-byte row.
        clra
        staa    *0x91
        jsr     video_pattern
        jsr     text_palette
        jsr     video_hold
        ; Mode 1: 16 horizontal palette bands, each bank shows eight.
        ldaa    #PAL_BACKGROUND
        jsr     solid_palette
        ldaa    #0x3A
        staa    *0x90
        jsr     video_timing
        ldaa    #1
        staa    *0x91
        jsr     video_pattern
        ldx     #video_palette16
        stx     *0x93
        ldx     #0x0500
video_pal16_next:
        stx     *0x95
        ldx     *0x93
        ldaa    0,x
        inx
        stx     *0x93
        ldx     *0x95
        staa    0,x
        inx
        cpx     #0x0510
        bne     video_pal16_next
        jsr     video_hold
        ; Mode 2: monochrome fine checkerboard (AA/55 alternating rows).
        ldaa    #PAL_BACKGROUND
        jsr     solid_palette
        ldaa    #0x5A
        staa    *0x90
        jsr     video_timing
        ldaa    #2
        staa    *0x91
        jsr     video_pattern
        ; Repeat black/white across all sixteen palette entries.
        ldx     #0x0500
video_mono_next:
        ldaa    #0xFF
        staa    0,x
        clra
        staa    1,x
        inx
        inx
        cpx     #0x0510
        bne     video_mono_next
        jsr     video_hold
        ; Mode 3: four horizontal colour stripes, repeated per bank.
        ldaa    #PAL_BACKGROUND
        jsr     solid_palette
        ldaa    #0x7A
        staa    *0x90
        jsr     video_timing
        ldaa    #3
        staa    *0x91
        jsr     video_pattern
        jsr     text_palette
        jsr     video_hold
        ; Restore known good Mode 0 and original CRTC table, bank zero.
        ldaa    #PAL_BLUE
        jsr     solid_palette
        ldaa    #0x1A
        staa    *0x90
        staa    *0x02
        ldx     #crtc_values
        jsr     video_write_crtc
        rts

video_timing:
        ldaa    *0x90
        staa    *0x02
        bita    #0x40
        bne     video_interlace
        ldx     #video_256_crtc
        bra     video_write_crtc
video_interlace:
        ldx     #video_512_crtc
video_write_crtc:
        clrb
video_crtc_next:
        stab    0x0400
        ldaa    0,x
        staa    0x0401
        inx
        incb
        cmpb    #0x10
        bne     video_crtc_next
        rts

; Fill both banks (except legacy BFFF handshake byte). Derive pattern
; from window address: no dependence on main RAM or host execution.
video_pattern:
        clra
        staa    *0x92
video_bank_next:
        ldaa    *0x90
        ldab    *0x92
        beq     video_bank_set
        oraa    #0x04
video_bank_set:
        staa    *0x02
        ldx     #0x4000
video_pixel_next:
        stx     *0x93
        ldaa    *0x91
        beq     video_vertical
        cmpa    #1
        beq     video_sixteen
        cmpa    #2
        beq     video_checker
        ; Mode 3: use row address bits 5..6 for four wide bands.
        ldaa    *0x93
        lsra
        lsra
        lsra
        lsra
        lsra
        anda    #3
        bra     video_expand2
video_vertical:
        ; 40 bytes per stripe in the nominal 160-byte visible row.
        ldaa    *0x94
        cmpa    #40
        bcs     video_black
        cmpa    #80
        bcs     video_redbar
        cmpa    #120
        bcs     video_yellowbar
        ldaa    #0xFF
        bra     video_pixel_store
video_black:
        clra
        bra     video_pixel_store
video_redbar:
        ldaa    #0x55
        bra     video_pixel_store
video_yellowbar:
        ldaa    #0xAA
        bra     video_pixel_store
video_sixteen:
        ; 16 rows per colour, eight per bank. Replicate nibble.
        ldaa    *0x93
        lsra
        lsra
        lsra
        lsra
        anda    #7
        ldab    *0x92
        beq     video_nibble
        oraa    #8
video_nibble:
        tab
        asla
        asla
        asla
        asla
        aba
        bra     video_pixel_store
video_checker:
        ldaa    *0x93
        bita    #1
        beq     video_checker_a
        ldaa    #0x55
        bra     video_pixel_store
video_checker_a:
        ldaa    #0xAA
        bra     video_pixel_store
video_expand2:
        ; A=0..3 -> 00/55/AA/FF, repeated two-bit pixel.
        tab
        asla
        asla
        aba
        tab
        asla
        asla
        asla
        asla
        aba
video_pixel_store:
        staa    0,x
        inx
        cpx     #0xBFFF
        beq     video_bank_end
        jmp     video_pixel_next
video_bank_end:
        ldaa    *0x92
        bne     video_pattern_done
        ldaa    #1
        staa    *0x92
        jmp     video_bank_next
video_pattern_done:
        ldaa    *0x90
        staa    *0x02
        rts

; Fixed elapsed time from existing timer, independent of experimental VSYNC.
; Four long gaps = 8388608 timer ticks, ~2.1 s at emulator 4 MHz.
video_hold:
        jsr     long_gap
        jsr     long_gap
        jsr     long_gap
        jsr     long_gap
        rts

video_256_crtc:
        .byte 0x7F,0x50,0x68,0x4C
        .byte 0x26,0x00,0x20,0x22
        .byte 0x04,0x07,0x20,0x00
        .byte 0x00,0x01,0x00,0x01
video_512_crtc:
        .byte 0x7F,0x50,0x68,0x4C
        .byte 0x26,0x00,0x20,0x22
        .byte 0x07,0x0F,0x20,0x00
        .byte 0x00,0x01,0x00,0x01
video_palette16:
        .byte 0xFF,0x1F,0xE3,0x03
        .byte 0xFC,0x1C,0xE0,0x00
        .byte 0x92,0x7F,0xEF,0x73
        .byte 0xFE,0x7E,0xEE,0x41

; Internal RAM failure: SHORT, LONG, repeat. No stack or RAM accesses.
; Inline the proven timer output-compare sequence; X is the tick count.
; IRQs remain masked; host remains held in reset.
intram_failed:
        ; No stack: paint red directly before the repeating error code.
        ldaa    #PAL_RED
        ldx     #0x0500
fatal_palette_next:
        staa    0,x
        inx
        cpx     #0x0510
        bne     fatal_palette_next
        ldx     #0x00F0
ir_beep_short:
        ldaa    *0x08
        anda    #0x1F           ; Keep control bits, not status flags
        eora    #0x01           ; Toggle OLVL
        staa    *0x08
        ldaa    *0x08           ; Read TCSR before writing OCR to clear old OCF
        ldd     *0x09           ; Read free-running counter
        addd    #0x0800         ; Schedule next compare
        std     *0x0B           ; Write OCR high then low
ir_wait_short:
        ldaa    *0x08
        bita    #0x40           ; OCF (not input capture)
        beq     ir_wait_short
        dex
        bne     ir_beep_short
        ldx     #0x0140
ir_beep_gap:
        ldaa    *0x08
        anda    #0x1E           ; Keep control bits; OLVL = 0
        staa    *0x08
        ldaa    *0x08           ; Read TCSR before writing OCR to clear old OCF
        ldd     *0x09           ; Read free-running counter
        addd    #0x0800         ; Schedule next compare
        std     *0x0B           ; Write OCR high then low
ir_wait_gap:
        ldaa    *0x08
        bita    #0x40           ; OCF (not input capture)
        beq     ir_wait_gap
        dex
        bne     ir_beep_gap
        ldx     #0x0600
ir_beep_long:
        ldaa    *0x08
        anda    #0x1F           ; Keep control bits, not status flags
        eora    #0x01           ; Toggle OLVL
        staa    *0x08
        ldaa    *0x08           ; Read TCSR before writing OCR to clear old OCF
        ldd     *0x09           ; Read free-running counter
        addd    #0x0800         ; Schedule next compare
        std     *0x0B           ; Write OCR high then low
ir_wait_long:
        ldaa    *0x08
        bita    #0x40           ; OCF (not input capture)
        beq     ir_wait_long
        dex
        bne     ir_beep_long
        ldx     #0x0400
ir_beep_pause:
        ldaa    *0x08
        anda    #0x1E           ; Keep control bits; OLVL = 0
        staa    *0x08
        ldaa    *0x08           ; Read TCSR before writing OCR to clear old OCF
        ldd     *0x09           ; Read free-running counter
        addd    #0x0800         ; Schedule next compare
        std     *0x0B           ; Write OCR high then low
ir_wait_pause:
        ldaa    *0x08
        bita    #0x40           ; OCF (not input capture)
        beq     ir_wait_pause
        dex
        bne     ir_beep_pause
        jmp     intram_failed

; v1.1.2: corrected timer/speaker routines (wait for OCF, not ICF).
chirp:
        ldx     #0x00F0
chirp_loop:
        ldaa    *0x08
        anda    #0x1F           ; Keep control bits, not status flags
        eora    #0x01           ; Toggle OLVL
        staa    *0x08
        jsr     timer_tick
        dex
        bne     chirp_loop
        rts

long_chirp:
        ldx     #0x0600
long_chirp_loop:
        ldaa    *0x08
        anda    #0x1F           ; Keep control bits, not status flags
        eora    #0x01           ; Toggle OLVL
        staa    *0x08
        jsr     timer_tick
        dex
        bne     long_chirp_loop
        rts

short_gap:
        ldx     #0x0140
short_loop:
        jsr     quiet_tick
        dex
        bne     short_loop
        rts

long_gap:
        ldx     #0x0400
long_loop:
        jsr     quiet_tick
        dex
        bne     long_loop
        rts

quiet_tick:
        ldaa    *0x08
        anda    #0x1E           ; Keep control bits; OLVL = 0
        staa    *0x08
        jsr     timer_tick
        rts

timer_tick:
        ldaa    *0x08           ; Read TCSR before writing OCR to clear old OCF
        ldd     *0x09           ; Read free-running counter
        addd    #0x0800         ; Schedule next compare
        std     *0x0B           ; Write OCR high then low
wait_ocf:
        ldaa    *0x08
        bita    #0x40           ; OCF (not input capture)
        beq     wait_ocf
        rts

; Put each 16-bit vector on its own line to avoid ASxxxx listing
; continuation-row parsing problems. Last vector ($FFFE) = reset.
        .org 0xFFF0
        .word   0xC000
        .word   0xC000
        .word   0xC000
        .word   0xC000
        .word   0xC000
        .word   0xC000
        .word   0xC000
        .word   0xC000
