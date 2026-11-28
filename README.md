# Torch Triple X DiagROM v1.2.2

**Major update since v0.9 and v1.0**

This release is a substantial development of the Torch Triple X diagnostic ROM, incorporating improvements made during the restoration and fault-finding of a real Torch Triple X computer.

## Diagnostic capabilities

- HD6303 service processor internal RAM testing.
- Full 64KB video RAM testing.
- 68010 processor bootstrap verification.
- Mainboard RAM testing (1024KB).
- Limpet expansion RAM testing (1024KB).
- Separate reporting of mainboard and Limpet memory faults.
- Multiple memory test patterns.
- Read-only and read/write memory testing.
- Detailed error counts and XOR masks to assist with identifying faulty data lines and individual memory devices.
- Improved on-screen diagnostic reporting.

## Hardware testing

This version has been tested using both the Torch Triple X emulator and original Torch Triple X hardware fitted with a Limpet memory expansion board.

The diagnostic ROM has already proved useful in identifying real memory faults and subsequent repair attempts to a real Torch Triple X.

## Downloads

A compiled ROM image is provided for programming directly into a suitable EPROM e.g. a 128 kilobit (16K x 8 bit) Hitachi HN27128AG or similar. The assembly source code is also available for anyone wishing to investigate, modify or extend the diagnostics.

## Known limitations

Passing all diagnostic tests does not necessarily indicate that every subsystem of the Torch is fully operational. Intermittent faults, video timing issues, SCSI communication problems and temperature-related hardware failures may require additional investigation.

Development is ongoing!
