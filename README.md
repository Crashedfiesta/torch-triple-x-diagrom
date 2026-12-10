# TorchDIAG – Torch Triple X Diagnostic Firmware

TorchDIAG is a standalone diagnostic ROM developed for the Torch Triple X computer to assist with hardware fault finding, testing and restoration.

It replaces the original Caretaker ROM and provides a series of hardware tests without requiring a working operating system, hard disk or floppy disk.

TorchDIAG has been developed and tested using both original Torch Triple X hardware and the Torch Triple X emulator.

## Overview

The Torch Triple X uses an unusual dual-processor architecture (this was the 1980s!), comprising a Motorola 68010 main processor and a Hitachi HD6303 service processor.

TorchDIAG makes use of both processors to perform hardware diagnostics. Initial tests are performed by the HD6303 before releasing the 68010 to carry out more extensive memory and peripheral testing.

The diagnostic firmware is designed to operate from video RAM, allowing testing to take place even when main system RAM is defective.

## Current Versions

| Diagnostic | Version |
|---|---|
| TorchDIAG | v1.7.0 |
| Limpet Debug | v0.2 |
| ERMA Bootstrap Debug | v0.1 |

## Features

### Power-On Diagnostics

The initial diagnostic sequence is performed by the HD6303 service processor and includes:

- HD6303 internal RAM testing.
- 64KB video RAM testing.
- Verification of the 68010 bootstrap executable.
- Main processor reset and release.
- Verification of communication between the two processors.
- Screen colour and audible diagnostic indications.

These tests are designed to identify faults that may prevent the original Caretaker firmware from starting the system.

### Video Diagnostics

A series of visual test patterns is displayed during startup to assist with diagnosis of the video circuitry.

These include:

- Solid red, green, blue and white screens.
- Four-colour vertical bars.
- Sixteen-colour palette bands.
- High-resolution monochrome checkerboard.
- Horizontal colour stripes.
- Tests covering all four video mode selections.

The video tests are intended for visual inspection rather than automated pass/fail testing. Some of the higher-resolution video mode timings remain experimental and may not work correctly.

Following completion of the video tests, the normal diagnostic display is restored.

### Main RAM Diagnostics

The main memory tests include:

- Data bus testing.
- Testing of the standard 1MB main RAM.
- Multiple memory test patterns.
- Read and write verification.
- Data mismatch counting.
- Bus error detection and recovery.
- Reporting of failing memory addresses.
- XOR masks to assist with identification of defective data lines or DRAM devices.

### Limpet Expansion RAM Diagnostics

The additional 1MB RAM provided by the Limpet expansion board is tested separately from main memory.

This allows faults affecting expansion memory to be distinguished from those affecting the motherboard RAM.

Recoverable expansion memory errors are reported without preventing the remaining diagnostic tests from running.

### RAM Execution Tests

Introduced in v1.7.0, the RAM execution tests extend the existing memory diagnostics beyond simple data integrity testing.

A small executable routine is copied into each memory region that has passed its data tests. The copied instructions are verified before execution.

The routine tests:

- Instruction fetching from RAM.
- Relative branching.
- Subroutine calls.
- Scratch stack push and pop operations.
- Generation of a known result signature.
- Successful return to the diagnostic firmware in video RAM.

The main RAM execution test uses address `$001011EA`, corresponding to the relocated entry point of the original ERMA firmware.

This helps identify faults that may affect program execution even when ordinary memory read and write operations appear to work correctly.

### SCSI Diagnostics

Basic testing of the onboard NCR5380 SCSI interface is included.

The diagnostic performs:

- SCSI controller checks.
- Target selection.
- TEST UNIT READY.
- READ(6) of the first sector.
- Status, message and parity checks.

The current test targets SCSI ID 0, LUN 0, using programmed I/O.

No SCSI disk write commands are intentionally issued.

An attached SCSI device is not required for the memory diagnostics to operate.

### Continuous Testing

Following the initial power-on tests, TorchDIAG continuously repeats the main diagnostic sequence.

This is particularly useful when investigating intermittent, temperature-related or mechanically sensitive hardware faults.

The display includes:

- Current diagnostic run number.
- Number of failed diagnostic runs.
- Current test results.
- First recorded failure.
- First failing run number.
- Fault address and XOR mask, where applicable.
- Processor function code information for supported execution faults.

A two-second pause is provided between diagnostic runs.

The first recorded failure is retained until the machine is reset, allowing intermittent faults to be identified even if subsequent tests pass.

### Diagnostic Display

Test results are colour-coded for easy identification.

| Colour | Meaning |
|---|---|
| Green | Test passed |
| Red | Test failed or bus error detected |
| Yellow | Test in progress, warning or informational status |

Audible diagnostic codes are also provided to assist with fault finding when the video output is unavailable.

Additional solid-screen colour indications are used during early startup and selected fatal processor timeout conditions.

## Specialist Diagnostic ROMs

In addition to the main TorchDIAG firmware, additional dedicated diagnostic ROMs have been developed to assist with more detailed hardware investigations.

### Limpet Debug v0.2

The Limpet Debug ROMs are designed for investigating faults affecting the Limpet memory expansion board.

Three diagnostic ROMs are available:

| ROM | Function |
|---|---|
| `torchdiag_limpet_read.rom` | Continuous memory reads |
| `torchdiag_limpet_write.rom` | Continuous memory writes |
| `torchdiag_limpet_verify.rom` | Continuous write, read and verification |

The combined verification ROM alternates the 32-bit data patterns `$5555AAAA` and `$AAAA5555` at memory address `$00200000`.

The diagnostic records:

- Successfully completed writes.
- Write bus errors.
- Successfully completed reads.
- Read bus errors.
- Matching data.
- Data mismatches.
- Expected and received data.
- XOR difference masks.
- Persistent first data mismatch information.

These diagnostics generate repetitive memory accesses, which is useful when examining signals with an oscilloscope or logic analyser.

They operate from video RAM and do not require functional main system RAM.

The specialist Limpet ROMs test a single longword address and are intended to supplement, rather than replace, the full expansion memory tests in TorchDIAG.

### ERMA Bootstrap Debug v0.1

The ERMA Bootstrap Debug ROM is an experimental diagnostic designed to investigate failures occurring during the original Caretaker-to-ERMA processor handover.

Unlike the standard TorchDIAG firmware, this diagnostic closely reproduces the original ERMA startup sequence identified through reverse engineering of the Caretaker ROM.

The diagnostic includes:

- Original-style 68010 reset vectors.
- Bounded memory discovery using complementary data patterns.
- Four expected bus error exceptions.
- Bus error exception frame inspection.
- Exception stack pointer verification.
- Fault address and special status word reporting.
- Relocation of the actual supervisor stack into main RAM.
- Original-style executable relocation.
- Execution from the original ERMA entry address.
- Verification of the original Caretaker acknowledgement mechanism.

Progress through the bootstrap is recorded at individual stages.

The final diagnostic report is generated independently by the HD6303 service processor, allowing results to be displayed even if the 68010 has halted.

Separate ROM configurations are available for:

| Installed RAM | ROM image |
|---|---|
| 1MB main RAM | `torchdiag_erma_v01_1mb.rom` |
| 1MB main RAM + 1MB Limpet | `torchdiag_erma_v01.rom` |


The ERMA Bootstrap Debug ROM performs a single diagnostic sequence rather than continuous testing.

It is a reconstruction of the original bootstrap process, not a replacement for the original ERMA firmware.

## Installation

TorchDIAG is designed to replace the original 16KB Caretaker EPROM on the Torch Triple X motherboard.

1. Download or compile the required diagnostic ROM image.
2. Program the image into a suitable compatible EPROM.
3. Switch off the Torch Triple X.
4. Remove the original Caretaker EPROM and install the diagnostic EPROM, observing the correct orientation.
5. Switch on the computer.
6. Observe the diagnostic results.

Retain the original Caretaker EPROM for normal operation.

The main diagnostic ROM does not require Unix, OpenTop, a hard disk, a key disk or a working keyboard and mouse.

## Building from Source

TorchDIAG is written in HD6303 and Motorola 68010 assembly language.

The following tools are required:

- ASxxxx assembler (`as6801`)
- VASM Motorola syntax assembler (`vasmm68k_mot`)
- Python 3
- GNU Make

Ensure that the assemblers are available in your system PATH.

From the source directory, run:

```bash
make clean
make
```

The main diagnostic ROM will be generated as:

```text
build/torchdiag_v170.rom
```

The specialist diagnostic packages include their own build instructions and Makefiles.

All ROM images are 16,384 bytes (16KB).

## Running in the Torch Triple X Emulator

TorchDIAG can also be used with the Torch Triple X emulator.

The emulator is available at:

https://github.com/Crashedfiesta/torch-triple-x-emulator

An example command for running the main diagnostic is:

```bash
TORCH_RAW_VIDEO=1 \
TORCH_DIAG_VRAM_BOOT=1 \
TORCH_BFFF_STRICT=1 \
./triplex --rom torchdiag_v170.rom \
--host --sdl --scale 1
```

A disk image may optionally be attached to exercise the SCSI diagnostic.

The emulator also supports hardware fault injection, allowing various diagnostic failure conditions to be reproduced without requiring defective physical hardware.

Supported fault injection options include:

| Environment variable | Simulated fault |
|---|---|
| `TORCH_INTRAM_FAULT` | HD6303 internal RAM fault |
| `TORCH_VRAM_FAULT` | Video RAM fault |
| `TORCH_MAIN_RAM_FAULT` | Main RAM data fault |
| `TORCH_MAIN_RAM_BERR` | Main RAM bus error |
| `TORCH_LIMPET_RAM_FAULT` | Expansion RAM data fault |
| `TORCH_LIMPET_RAM_BERR` | Expansion RAM bus error |
| `TORCH_SCSI_NO_TARGET` | Missing SCSI target |
| `TORCH_SCSI_MODE_FAULT` | SCSI mode register fault |
| `TORCH_SCSI_REQ_FAULT` | SCSI transfer fault |
| `TORCH_SCSI_PARITY_FAULT` | SCSI parity fault |
| `TORCH_SCSI_BERR` | SCSI register bus error |

Fault injection support depends on the emulator version and the diagnostic being used.

## Current Diagnostic Coverage

| Subsystem | Coverage |
|---|---|
| HD6303 service processor | Internal RAM and startup operations |
| 68010 main processor | Bootstrap, instruction execution and exception handling |
| Video RAM | Startup memory testing |
| Video controller | Visual test patterns |
| Colour palette | Visual colour testing |
| Main RAM | Data and execution testing |
| Limpet RAM | Data and execution testing |
| NCR5380 SCSI | Basic programmed I/O testing |
| ACIA | Passive status reporting |
| MC68451 MMU | No dedicated diagnostic |
| DMA controller | No dedicated diagnostic |
| LANCE Ethernet | Not currently tested |
| SCC serial controller | Not currently tested |

A successful TorchDIAG run does not guarantee that every component of the Torch Triple X is functioning correctly.

Some intermittent hardware faults may also prevent the diagnostic firmware itself from operating or reporting reliable results.

## Hardware Testing

TorchDIAG has been developed alongside, and to assist with, the restoration of an original Torch Triple X.

The main diagnostic firmware and Limpet Debug ROMs have been successfully operated on real hardware and have assisted with the investigation of:

- Main RAM faults.
- Video RAM faults.
- Limpet expansion memory faults.
- Bus errors.
- Intermittent bus connectivity.
- Processor startup failures.
- Graphical corruption.
- SCSI communication problems.
- Suspected temperature-related faults.
- Poor solder joints and intermittent IC socket connections.

The ERMA Bootstrap Debug ROM has successfully completed emulator testing but is yet to be tested on the real thing. Don't @ me.

## Safety and Limitations

**TorchDIAG performs destructive memory tests.**

It is intended for standalone hardware diagnostics and must not be run alongside a working operating system (but if you're using this you probably don't have one!).

Although no disk write commands are intentionally issued, it is recommended that valuable storage devices are disconnected when they are not required for testing.

Initial testing on faulty hardware should be supervised, particularly when testing execution from potentially defective RAM.

Always switch off the computer before changing EPROMs, removing expansion boards or reseating components!

I will not be held responsible for any damage you may cause to yourself, or (worse) your precious hardware, or your cat exploding.

Errors and omissions excluded. Whatever that means.

## Project History

TorchDIAG was originally developed to assist with the restoration of a faulty Torch Triple X for which suitable diagnostic firmware was not readily available.

What began as a relatively simple memory testing ROM has accidentally evolved into a reasonably comprehensive collection of diagnostic tools covering processor startup, memory integrity, video output, peripheral communication and intermittent hardware faults.

Development will continue alongside the attempts at restoration of the original hardware (nearly cracked it!) and development of the Torch Triple X emulator.
