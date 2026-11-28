# TorchDiagROM v1.2.2 — extended motherboard and Limpet RAM scans

Based on **v1.2.1**. The four 16-bit bus-probe phases at `$100000` remain unchanged.

## New behaviour

- A normal **data mismatch** does **not** stop the full 1 MB main DRAM test. The two 32-bit fill/verify patterns and walking-one tests all complete, including after errors.
- Each memory region gets a 32-bit count of failed comparisons and a combined 32-bit XOR mask. In the display's lower region, `MAIN ERR $xxxxxxxx XOR $xxxxxxxx` and `LIMP ERR $xxxxxxxx XOR $xxxxxxxx` show the counts and masks.
- The detailed `FAULT ADDRESS/EXPECTED/ACTUAL/XOR MASK` fields show the **first** failing longword in the main test (or the Limpet test if main had no errors). Additional failures are summarised by count and combined mask, not individually listed.
- The main RAM test is followed by the Limpet test **even if main RAM produced data errors**. Both statuses display independently.
- A hardware **bus error** still immediately invokes the existing bus-error handler. A *hung* bus cycle still triggers the HD6303 watchdog. These cannot be safely continued using the same logic as ordinary readback mismatches.
- A changing heartbeat is retained during all 4 KB memory blocks.
- Existing early HD6303 RAM and VRAM tests, CRTC and palette setup, VRAM-host bootstrap and beep codes remain unchanged.

## Build

```bash
make clean
make
```

Output: `build/torchdiag_6303_extended_scan_v122.rom` (must be exactly 16,384 bytes).

Now tested on real hardware and confirmed working.

## Interpret results

For D10, XOR `$04000400` means the same 16-bit data-bus bit failed in each of the two 16-bit transfers of a 32-bit longword, possibly at different points in the sweep. Additional nonzero bits in the combined mask indicate other bit positions have also failed somewhere in that region. Counts reflect **failed comparisons**, not unique locations.

This is a **destructive** RAM test. Other than the probe at `$100000`, all test accesses remain within the two 1 MB RAM regions.
