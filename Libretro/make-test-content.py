#!/usr/bin/env python3
"""Writes tiny programs that boot on the libretro cores, for Libretro/SmokeTest.

  test.nes  NES: sets the backdrop to red and turns the background on (the screen goes red)
  test.nds  DS: powers engine A on the top screen and sets its backdrop to red
  test.z64  N64: starts video timing, then idles (checks startup, OpenGL and save states, not drawing)
  test.dol  GameCube: an idle loop (same)
  test.elf  Dreamcast: fills a framebuffer with red, also used as the CHD bootstrap
  psp.elf   PSP: displays red via sceDisplay, also used as a PSP ISO executable

Usage: make-test-content.py <output dir>
"""
import os
import struct
import subprocess
import sys
import tempfile

out = sys.argv[1]
os.makedirs(out, exist_ok=True)


def nes():
    code = bytes([
        0x78, 0xD8,                    # SEI; CLD
        0x2C, 0x02, 0x20, 0x10, 0xFB,  # wait for vblank
        0x2C, 0x02, 0x20, 0x10, 0xFB,  # and again, so the PPU is warm
        0xA9, 0x3F, 0x8D, 0x06, 0x20,  # PPUADDR = $3F00 (backdrop colour)
        0xA9, 0x00, 0x8D, 0x06, 0x20,
        0xA9, 0x16, 0x8D, 0x07, 0x20,  # colour $16, red
        0xA9, 0x00, 0x8D, 0x06, 0x20, 0x8D, 0x06, 0x20,  # PPUADDR back to $0000
        0xA9, 0x0A, 0x8D, 0x01, 0x20,  # PPUMASK: show the background (empty tiles: all backdrop)
        0x4C, 0x28, 0xC0,              # loop forever
        0x40,                          # RTI, for NMI and IRQ
    ])
    prg = bytearray(16384)
    prg[:len(code)] = code
    prg[0x3FFA:0x4000] = struct.pack('<HHH', 0xC02B, 0xC000, 0xC02B)
    header = b'NES\x1a' + bytes([1, 1, 0, 0]) + bytes(8)
    return header + prg + bytes(8192)


def assemble_arm(source):
    """Assembles ARM code with Xcode's clang and returns the raw .text bytes."""
    with tempfile.TemporaryDirectory() as tmp:
        obj = os.path.join(tmp, 'code.o')
        subprocess.run(['xcrun', 'clang', '-target', 'armv5te-none-eabi', '-c', '-x', 'assembler', '-',
                        '-o', obj], input=source.encode(), check=True)
        elf = open(obj, 'rb').read()
    shoff, = struct.unpack_from('<I', elf, 0x20)
    shentsize, shnum, shstrndx = struct.unpack_from('<HHH', elf, 0x2E)
    def section(i):
        return struct.unpack_from('<IIIIIIIIII', elf, shoff + i * shentsize)
    names = section(shstrndx)[4]
    for i in range(shnum):
        name, _, _, _, offset, size = section(i)[:6]
        if elf[names + name:elf.index(b'\0', names + name)] == b'.text':
            return elf[offset:offset + size]
    raise SystemExit('no .text')


def crc16(data):
    crc = 0xFFFF
    for byte in data:
        crc ^= byte
        for _ in range(8):
            crc = (crc >> 1) ^ 0xA001 if crc & 1 else crc >> 1
    return crc


def nds():
    arm9 = assemble_arm('''
        ldr r0, =0x04000304   @ POWCNT1: LCDs and engine A on, engine A on the top screen
        ldr r1, =0x8003
        str r1, [r0]
        ldr r0, =0x04000000   @ DISPCNT: normal display, no layers, so the backdrop shows
        ldr r1, =0x00010000
        str r1, [r0]
        ldr r0, =0x05000000   @ backdrop colour: red
        mov r1, #0x1F
        strh r1, [r0]
    1:  b 1b
        .ltorg
    ''')
    arm7 = assemble_arm('1: b 1b')
    header = bytearray(0x200)
    header[0:12] = b'OPENEMUTEST\0'
    header[12:16] = b'####'   # the game code that marks homebrew
    header[16:18] = b'00'
    struct.pack_into('<IIII', header, 0x20, 0x8000, 0x02000000, 0x02000000, len(arm9))  # past the secure area
    struct.pack_into('<IIII', header, 0x30, 0xC000, 0x02380000, 0x02380000, len(arm7))
    struct.pack_into('<II', header, 0x80, 0x10000, 0x4000)
    struct.pack_into('<H', header, 0x15C, 0xCF56)    # the logo's checksum, which loaders verify
    struct.pack_into('<H', header, 0x15E, crc16(header[:0x15E]))
    rom = bytearray(0x10000)
    rom[:0x200] = header
    rom[0x8000:0x8000 + len(arm9)] = arm9
    rom[0xC000:0xC000 + len(arm7)] = arm7
    return bytes(rom)


def n64():
    rom = bytearray(0x200000)
    struct.pack_into('>IIII', rom, 0, 0x80371240, 0x0000000F, 0x80000400, 0x0000144C)
    rom[0x20:0x34] = b'OPENEMU TEST        '
    rom[0x3B:0x3F] = b'NOEE'
    struct.pack_into('>7I', rom, 0x1000,
                     0x3C08A440,   # lui t0, 0xA440        video interface
                     0x3409020C,   # ori t1, zero, 524     lines per frame (the boot may have set 525)
                     0xAD090018,   # sw t1, 0x18(t0)       VI_V_SYNC
                     0x34090002,   # ori t1, zero, 2
                     0xAD09000C,   # sw t1, 0x0C(t0)       VI_V_INTR: interrupt each frame, which ends it
                     0x08000105,   # j . (0x80000414)
                     0)            # nop
    return bytes(rom)


def dol():
    header = bytearray(0x100)
    struct.pack_into('>I', header, 0x00, 0x100)         # text0 file offset
    struct.pack_into('>I', header, 0x48, 0x80003100)    # text0 address
    struct.pack_into('>I', header, 0x90, 0x20)          # text0 size
    struct.pack_into('>I', header, 0xE0, 0x80003100)    # entry point
    text = struct.pack('>I', 0x48000000) + bytes(0x1C)   # b .
    return bytes(header) + text


def dreamcast():
    """SH-4, loaded and started at 0x8C010000 by Flycast's HLE BIOS: turns on a 640x480 RGB565
    framebuffer and keeps filling video RAM with red."""
    literals = [0xA05F8044, 0x00800005,   # FB_R_CTRL: enabled, RGB565, 27 MHz pixel clock
                0xA05F805C, 0x00177D3F,   # FB_R_SIZE: 320 words x 480 lines, modulus 1
                0xA05F8050,               # FB_R_SOF1: framebuffer at 0
                0xA5000000, 0xF800F800,   # video RAM (32-bit area), two red pixels
                0x00025800, 0xA05F80E8]    # 640x480 RGB565 and VO_CONTROL
    ops = []                               # (opcode, literal index or None, branch target or None)
    def lit(reg, index): ops.append((0xD000 | reg << 8, index, None))
    def op(word): ops.append((word, None, None))
    lit(3, 0); lit(4, 1); op(0x2342)      # mov.l r4, @r3
    lit(3, 2); lit(4, 3); op(0x2342)
    lit(3, 4); op(0xE400); op(0x2342)     # mov #0, r4
    lit(3, 8); op(0x2342)                 # clear video blanking
    fill = len(ops)
    lit(0, 5); lit(1, 6); lit(2, 7)
    loop = len(ops)
    op(0x2012)                            # mov.l r1, @r0
    op(0x7004)                            # add #4, r0
    op(0x4210)                            # dt r2
    ops.append((0x8B00, None, loop))      # bf loop
    ops.append((0xA000, None, fill))      # bra fill (and fill again)
    op(0x0009)                            # nop (delay slot)
    code_size = len(ops) * 2
    pool = (code_size + 3) & ~3
    words = []
    for i, (word, index, target) in enumerate(ops):
        pc = i * 2
        if index is not None:             # mov.l @(disp, PC): (PC & ~3) + 4 + disp * 4
            word |= (pool + index * 4 - ((pc & ~3) + 4)) // 4
        elif target is not None:          # bf / bra: PC + 4 + disp * 2
            disp = (target * 2 - (pc + 4)) // 2
            word |= disp & (0xFF if word == 0x8B00 else 0xFFF)
        words.append(word)
    code = struct.pack('<%dH' % len(words), *words) + bytes(pool - code_size)
    code += struct.pack('<%dI' % len(literals), *literals)
    entry = 0x8C010000
    header = b'\x7fELF' + bytes([1, 1, 1, 0]) + bytes(8)
    sections = 0x100 + len(code)   # one null section header: loaders insist on a section table
    header += struct.pack('<HHIIIIIHHHHHH', 2, 42, 1, entry, 52, sections, 0, 52, 32, 1, 40, 1, 0)
    phdr = struct.pack('<IIIIIIII', 1, 0x100, entry, entry, len(code), len(code), 5, 4)
    image = bytearray(0x100)
    image[:len(header)] = header
    image[52:52 + len(phdr)] = phdr
    return bytes(image) + code + bytes(40)


def psp():
    """PSP ELF with sceDisplay imports and a red 480x272 framebuffer."""
    base = 0x08804000
    elf = bytearray(0x300)
    elf[:7] = b'\x7fELF\x01\x01\x01'
    struct.pack_into('<HHIIIIIHHHHHH', elf, 16, 2, 8, 1, base + 64, 52, 0x200,
                     0x10a23001, 52, 32, 1, 40, 1, 0)
    struct.pack_into('<IIIIIIII', elf, 52, 1, 0x100, base, 0x100, 256, 256, 7, 256)
    elf[0x104:0x10c] = b'OpenEmu\0'
    # Module stub table and three sceDisplay imports.
    struct.pack_into('<II', elf, 0x12c, base + 160, base + 180)
    struct.pack_into('<IHHBBHII', elf, 0x1a0, base + 180, 0x100, 0x4001,
                     5, 0, 3, base + 192, base + 208)
    elf[0x1b4:0x1bf] = b'sceDisplay\0'
    struct.pack_into('<III', elf, 0x1c0, 0x0E20F177, 0x289D82FE, 0x984C27E7)
    for i in range(3):
        struct.pack_into('<II', elf, 0x1d0 + i * 8, 0x03e00008, 0)
    call = 0x0c000000 | ((base + 208) >> 2)
    code = [
        0x24040000, 0x240501e0, 0x24060110, call, 0,  # mode 0, 480 x 272
        0x3c080400, 0x3c090409, 0x240a00ff,          # VRAM, end, red
        0xad0a0000, 0x25080004, 0x1509fffd, 0,
        0x3c040400, 0x24050200, 0x24060003, 0x24070000,
        call + 2, 0,                                 # set framebuffer
        call + 4, 0, 0x1000fffd, 0,                   # wait for vblank
    ]
    struct.pack_into('<%dI' % len(code), elf, 0x140, *code)
    return elf


for name, build in [('psp.elf', psp), ('test.nes', nes), ('test.nds', nds), ('test.z64', n64), ('test.dol', dol),
                    ('test.elf', dreamcast)]:
    with open(os.path.join(out, name), 'wb') as f:
        f.write(build())
    print(os.path.join(out, name))
