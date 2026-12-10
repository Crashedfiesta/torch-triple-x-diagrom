# TorchDIAG v1.7.0 — RAM execution diagnostic source candidate

## New in this release

After each region passes its existing data tests, copy a position-independent 68010 routine into main RAM at `$001011EA` (ERMA entry) or Limpet RAM at `$002011EA`, verify each word, then call it. The payload branches, calls a local subroutine, pushes and pops a signature on an A6-based scratch stack near the payload, and returns through the VRAM supervisor stack. Compare the returned signature. This is a supervisor-program fetch test, not full ERMA relocation or MMU setup; A7 remains in VRAM intentionally to allow exception stacking even if the tested RAM is faulty. It does not certify actual supervisor-stack operation in tested RAM. Every sweep repeats both eligible execution tests. Failed data regions display EXEC SKIP. Results appear to the right of the RAM status rows; no change to existing video POST or SCSI test.

Yellow COPY/VERIFY/RUN status is drawn before each stage; green PASS after return; red FAIL/BERR with available address and XOR or FC. On a 68010 format-8 frame, the handler records the fault address and low three SSW bits (function code); other frames show stacked PC and FC FFFF (unknown). The raw vector/SSW are retained in VRAM at 0396/0394 until a later execution exception. A signature failure reports signature XOR rather than a RAM data-word XOR. The existing sticky first-failure mechanism records these failures too. BERR and selected synchronous exceptions discard the frame and restore the saved VRAM stack to continue. A corrupt instruction stream may still damage state or hang; recovery is not guaranteed. The 6303 watchdog uses the stage mailbox at 0303: solid magenta for a stalled main execution test, solid cyan for Limpet, then existing repeating three-long beeps. These colours are intended RGB values and may vary on hardware. It does not auto-reset a hung host.

No new emulator source is required. Existing fault injection in RAM will cause the data test to fail and the execution test to skip; it does not independently exercise instruction-fetch BERR. For a good test, run several sweeps, confirm both EXEC PASS, then test each existing RAM fault separately. Initial hardware use should be supervised, because corrupted executable RAM can execute unintended instructions. Use an idle SCSI bus and a copy of the disk image. No disk writes are intentionally issued.

The 68010 allocation is increased from 5376 to 6144 bytes, and the font moves to VRAM F800. The 6303 copier and packer are updated together. Static conservative instruction-length estimate approximately 5840 bytes; actual assembly size may differ. The packer was exercised with synthetic boundary inputs, not assembled firmware. Neither cross-assembler is installed here.


Based on the hardware-tested v1.5.3. No LANCE or SCC accesses restored. The previous graphical housekeeping changes are retained: initialise all 16 palette entries in every solid-colour path, repeat the four logical text colours across the 16 entries, restore the palette after each pause, disable the CRTC cursor, clip text writes to reserved rows, and check the font and stack guard at the beginning and end of each sweep. The physical palette addressing is still a hypothesis, not a verified mapping. The new labelled GREEN/RED/YELLOW samples are a direct test in the existing video mode, not a separate 16-colour ROM. FONT and STACK GUARD failures count as failures and are recorded in sticky history. Font check uses a fixed rotate-XOR signature of the supplied 760-byte asset; stack guard checks two sentinel longwords at $F000. Neither can guarantee that all VRAM or stack corruption is detected. If the renderer itself is damaged, its results may be unreliable. No emulator changes are included; the existing raw renderer may not implement all four modes correctly. The visible code/font band remains intentionally untouched.

## New: one-shot video POST

After the existing HD6303 internal RAM and VRAM checks and blue success checkpoint, the HD6303 runs a visual test sequence from EPROM with the host CPU held in reset. Each pattern is shown for about two seconds (four existing long quiet gaps; actual timing depends on the timer clock). No operator input is required. The visual test is not an automatic PASS/FAIL measurement of the RGB output.

1. Mode 0: solid red, green, blue and white, then four vertical bars (black/red/yellow/mint).
2. Mode 1: sixteen horizontal palette bands (one packed nibble value repeated per band).
3. Mode 2: monochrome fine checker pattern, alternating $AA/$55 by VRAM row.
4. Mode 3: four horizontal colour stripes repeated per bank.
5. Restore original known-good Mode 0 CRTC table and blue palette, clear both VRAM banks, and load the existing 68010 bootstrap/font/vectors. The numbered continuous tests then run, including the new execution checks. The video POST never repeats during the host sweeps.

P1.5/P1.6 mode selection follows the MAME Triple X driver (P1 bits 5..6); P1.3 stays high and P1.2 selects the VRAM bank. P1 values $1A/$3A/$5A/$7A select modes 0/1/2/3 in bank zero. Bank one adds $04. The experimental 256-line table changes R1 to $50 (80 character clocks, two bytes/clock); the 512-line table additionally uses R8=$07, R9=$0F (interlace sync/video assumption). Both retain the established R0/R2/R3/R4/R5/R6/R7 timings. Physical interlace addressing and palette indexing are unverified: wrong geometry, wrong colour order, or loss of monitor lock in experimental modes is possible. The timed sequence does not wait for VSYNC and restores the original table automatically. The existing timer compare wait assumes a functioning HD6303 timer, as do the original beep routines. The expected total hold time is about 17 seconds plus VRAM fill time; real timer speed may differ. No main RAM is used and no host firmware is overwritten because copying happens only afterwards. The final byte of each bank is left untouched, as in the original startup VRAM tests.

The existing emulator may not interpret P1 VMODE bits or interlaced scanout: TORCH_RAW_VIDEO=1 is required but does not itself guarantee mode-aware rendering. The full current video.c/video.h would be needed to implement accurate mode-aware rendering if absent. Test actual CRTC timing on hardware before treating any pattern as an electrical fault. The video POST remains unchanged from v1.6.0; see the execution tests and new allocations below. No prebuilt ROM is supplied; as6801/vasmm68k_mot are unavailable in the preparation environment.

## Build/run

```
make clean
make
```

Output `build/torchdiag_v170.rom` (16,384 bytes). Requires the same `as6801` and `vasmm68k_mot` as v1.4. No prebuilt ROM is included. Use a copy of a disk image initially:

```
TORCH_RAW_VIDEO=1 TORCH_DIAG_VRAM_BOOT=1 TORCH_BFFF_STRICT=1 \
./triplex --rom torchdiag_v170.rom --disk HD00.img --host --sdl --scale 1
```

## Continuous testing

- Power-on internal RAM and VRAM tests, bootstrap copy verification, colour transitions and fatal early beep sequences remain intact. These are one-time tests: the 68010 program, stack, font, vectors, mailbox and error history live in VRAM, so a destructive VRAM retest would destroy the running diagnostic.
- Each numbered host sweep reruns the main data-bus probe, main DRAM, SCSI read-only command test and Limpet DRAM. The ACIA line remains a passive boot-time status snapshot, not a loopback test.
- The 68010 publishes its memory result only after drawing the completed screen; it waits for the HD6303 to clear that result mailbox before beginning the next run. The service processor counts 100 new VSYNC input captures (nominally two seconds at 50 Hz). If VSYNC is absent, a bounded polling timeout falls back to four existing timer-based quiet gaps. Audio error sequences precede the pause and add to its duration. Emulator timing is simulated and wall-clock pause may vary; this is not a precision stopwatch.
- `RUN` is a ten-digit decimal number, starting at 1. `FAILED` counts completed sweeps containing at least one failure, not individual mismatches; multiple failures in the same sweep increment it once. A warning-only sweep does not increment it. Both counters are unsigned 32-bit values and wrap after 4,294,967,295.
- Current-result rows are cleared between passes, not during the pause. First failed run, subsystem and available memory address/XOR are retained in separate VRAM fields and displayed until power cycle/reset. For a data-bus probe failure, the first failing phase's combined XOR is reported (not the XOR of a single read); for BERR only the address is meaningful. For a peripheral failure, the first failing test label is retained. Current scan summaries still show mismatch counts and OR-ed XOR; current first detailed memory fault remains separate from the sticky history.
- Recoverable main/Limpet bus errors abort only that memory region and continue with remaining tests; the next pass retries the region. The VRAM stack is restored instead of retrying the failed bus cycle via RTE. An unexpected, unguarded BERR or a CPU bus that physically hangs without DTACK/BERR remains fatal; the SP watchdog is active during sweeps. The hardware still needs validation, especially recovery from real intermittent peripheral bus faults.

## Colours and beeps

Palette indices: 0 black ($FF), 1 red ($1F), 2 yellow ($03), 3 mint green ($41), inverted RGB332, repeated at indices 4–7, 8–11, and 12–15. The existing font expansion is masked with $55/$AA/$FF to select a foreground index; no additional framebuffer storage is needed.

- Green: successful tests and normal text.
- Red: failed tests, bus errors, mismatch counts/masks, failed-run counter and sticky first failure.
- Yellow: in progress, SCSI ID0 no response (target may be absent), ACIA status-only information. The ACIA status-only line does not itself make the sweep a warning.
- The normal four success beeps occur once per boot (the fourth on the first successful memory sweep); later successful memory sweeps are silent. Failed memory sweeps emit one LL (data) or LLS (BERR) sequence and resume after the pause. Fatal early errors and unrecoverable watchdog faults retain repeating beep patterns. Peripheral errors are reported visually as before, not as a new beep code.

## Existing peripheral checks and safety

SCSI ID0 LUN0: PIO TEST UNIT READY and READ(6) of sector zero (512 bytes), status/message/parity checks; no SCSI disk writes. A failed selected transaction may reset the SCSI bus. Test on an otherwise idle bus with no other initiator. Additional IDs/LUNs and non-512-byte sectors are not covered. SCC and LANCE are not tested. Main/Limpet RAM and VRAM startup tests are destructive; do not run alongside an OS. On a real hardware fault, loss of access to a controller may prevent clean shutdown of its DMA engine; test in the emulator first and supervise initial hardware use.

## Existing fault switches (set to 1, individually)

| Variable | Expected result |
|---|---|
| TORCH_INTRAM_FAULT | Fatal early red screen, SL |
| TORCH_VRAM_FAULT | Fatal early red screen, LS |
| TORCH_MAIN_RAM_FAULT | Red main failure, persistent first fault, failed count increments each sweep |
| TORCH_MAIN_RAM_BERR | Red main BERR; other tests continue |
| TORCH_LIMPET_RAM_FAULT | Red expansion failure |
| TORCH_LIMPET_RAM_BERR | Red expansion BERR; restart after pause |
| TORCH_SCSI_NO_TARGET | Yellow no response; warning-only if everything else passes |
| TORCH_SCSI_MODE_FAULT | Red SCSI mode register fail |
| TORCH_SCSI_REQ_FAULT | Red SCSI PIO/READ fail |
| TORCH_SCSI_PARITY_FAULT | Red SCSI parity fail |
| TORCH_SCSI_BERR | Red SCSI register BERR |

SCSI handshake/parity faults require an attached target. Faults remain enabled until emulator restart. Run at least three passes with each applicable fault, and test a good pass after reboot. No new emulator variables are required.

## Layout / validation

16 KiB EPROM: C000-CFFF HD6303, D000-E7FF host code (6144 bytes maximum), E800-EAFF font, EB00-EB0B vectors, EB0C-FFEF unused, FFF0-FFFF SP vectors. VRAM code 8000-97FF, font F800-FAFF, supervisor stack F000-F7EF (initial SSP F7F0). Execution state 0303 and 0388-0398. Existing renderer clears only 2000-7FFF and 9800-EFFF. The font is now above the stack; the two display bands remain unchanged. Packer rejects oversized code and overlaps.

Static source and unchanged layout checks only; neither required cross-assembler is available in this environment. Actual assembled code size, runtime, pause timing, and full regression testing remain to be confirmed on the user's build system. This is a source candidate, not a verified ROM image. Retain v1.6.0 as a comparison build. LANCE and SCC emulator fault switches no longer exercise any firmware path in this release.
