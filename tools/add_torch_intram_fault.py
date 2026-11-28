#!/usr/bin/env python3
"""Run from emulator directory; add independent HD6303 internal RAM fault."""
from pathlib import Path
import shutil
p=Path('triplex.c')
s=p.read_text()
if 'TORCH_INTRAM_FAULT' in s:
    raise SystemExit('Injector already present; no changes made')
old='if (addr >= 0x80 && addr < 0x100) return g_intram[addr - 0x80];'
new='''if (addr >= 0x80 && addr < 0x100) {
        uint8_t value = g_intram[addr - 0x80];
        if (addr == 0x00A9) {
            static int enabled = -1;
            static int logged = 0;
            if (enabled < 0) {
                const char *env = getenv("TORCH_INTRAM_FAULT");
                enabled = (env && strcmp(env, "1") == 0);
            }
            if (enabled && (value & 0x08)) {
                if (!logged) {
                    fprintf(stderr, "[TORCHDIAG] HD6303 internal RAM D3 stuck low at $00A9\\n");
                    logged = 1;
                }
                value &= 0xF7;
            }
        }
        return value;
    }'''
if s.count(old)!=1:
    raise SystemExit('Expected internal RAM read handler not found exactly once; no changes made')
bak=p.with_name('triplex.c.before_intram_fault.bak')
if bak.exists(): raise SystemExit('Backup already exists; no changes made')
shutil.copy2(p,bak)
p.write_text(s.replace(old,new))
print('Installed TORCH_INTRAM_FAULT=1; backup:',bak)
