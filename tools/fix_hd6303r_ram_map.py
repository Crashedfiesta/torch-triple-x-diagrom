#!/usr/bin/env python3
"""Correct the HD6303R RAM window in the current triplex.c; preserve fault injector."""
from pathlib import Path
import shutil
p = Path('triplex.c')
s = p.read_bytes()
changes = [(b'g_intram[0xC0]', b'g_intram[0x80]', 1),
           (b'addr >= 0x40 && addr < 0x100', b'addr >= 0x80 && addr < 0x100', 2),
           (b'g_intram[addr - 0x40]', b'g_intram[addr - 0x80]', 2),
           (b'$0040-$00FF', b'$0080-$00FF', 2),
           (b'(192 bytes)', b'(128 bytes)', 1)]
for old, new, count in changes:
    if s.count(old) != count:
        raise SystemExit(f'Unexpected source or already patched: {old!r}; no changes made')
    s = s.replace(old, new)
bak = p.with_name('triplex.c.before_hd6303r_ram_map.bak')
if bak.exists():
    raise SystemExit('Backup already exists; no changes made')
shutil.copy2(p, bak)
p.write_bytes(s)
print('HD6303R internal RAM corrected to $0080-$00FF; backup:', bak)
