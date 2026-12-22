"""Small ISO 9660 fixtures with no third-party software. chdman is for tests only."""
from pathlib import Path
import struct
import subprocess
import sys
import zlib

root = Path(sys.argv[1])
sector = 2048


def both(value):
    return struct.pack('<I', value) + struct.pack('>I', value)


def record(name, extent, size, directory=False):
    length = (34 + len(name)) & ~1
    data = bytearray(length)
    data[0] = length
    data[2:10] = both(extent)
    data[10:18] = both(size)
    data[18:25] = bytes([126, 1, 1, 0, 0, 0, 0])
    data[25] = 2 if directory else 0
    data[28:32] = bytes([1, 0, 0, 1])
    data[32] = len(name)
    data[33:33+len(name)] = name
    return data


def image(platform, entries):
    iso = bytearray(512 * sector)
    def put(n, data):
        iso[n*sector:n*sector+len(data)] = data
    pvd = bytearray(sector)
    pvd[:7] = b'\x01CD001\x01'
    pvd[8:40] = platform.ljust(32)
    pvd[40:72] = b'OPENEMU'.ljust(32)
    pvd[80:88] = both(512)
    pvd[120:132] = bytes([1, 0, 0, 1]*2 + [0, 8, 8, 0])
    # Both byte orders of the ISO root path table.
    pvd[132:140] = both(10)
    struct.pack_into('<I', pvd, 140, 18)
    struct.pack_into('>I', pvd, 148, 19)
    put(18, struct.pack('<BBIHBB', 1, 0, 20, 1, 0, 0))
    put(19, struct.pack('>BBIHBB', 1, 0, 20, 1, 0, 0))
    pvd[881] = 1
    pvd[156:190] = record(b'\0', 20, sector, True)
    put(16, pvd)
    put(17, b'\xffCD001\x01')
    for n, files in entries.items():
        data = record(b'\0', n, sector, True) + record(b'\1', 20, sector, True)
        for name, target, contents in files:
            data += record(name, target, sector if contents is None else len(contents), contents is None)
            if contents is not None:
                put(target, contents)
        put(n, data)
    return iso


def compress(name, iso, dvd=False):
    path = root / (name + '.iso')
    path.write_bytes(iso)
    if not dvd:
        cue = path.with_suffix('.cue')
        cue.write_text(f'FILE "{path.name}" BINARY\n TRACK 01 MODE1/2048\n INDEX 01 00:00:00\n')
        path = cue
    subprocess.run(['chdman', 'createdvd' if dvd else 'createcd', '-i', str(path),
                    '-o', str(path.with_suffix('.chd')), '-f'], check=True)


psp = image(b'PSP GAME', {20: [(b'PSP_GAME', 21, None)], 21: [(b'SYSDIR', 22, None)],
                         22: [(b'EBOOT.BIN', 23, (root/'psp.elf').read_bytes())]})
(root/'psp.iso').write_bytes(psp)
# CSO version 1 uses raw DEFLATE per 2 KiB sector and a 32-bit offset table.
cso = bytearray(struct.pack('<4sIQIBBH', b'CISO', 24, len(psp), sector, 1, 0, 0))
cso += bytes(4 * (len(psp) // sector + 1))
for n in range(len(psp) // sector):
    struct.pack_into('<I', cso, 24 + n * 4, len(cso))
    encoder = zlib.compressobj(wbits=-15)
    cso += encoder.compress(psp[n*sector:(n+1)*sector]) + encoder.flush()
struct.pack_into('<I', cso, 24 + len(psp) // sector * 4, len(cso))
(root/'psp.cso').write_bytes(cso)
compress('psx', image(b'PLAYSTATION', {20: [(b'PSX.EXE;1', 24, (root/'PSX.EXE').read_bytes())]}))
# A tiny MIPS program setting the GS background to red.
elf = bytearray(8192)
elf[:7] = b'\x7fELF\x01\x01\x01'
struct.pack_into('<HHIIIIIHHHHHH', elf, 16, 2, 8, 1, 0x100000, 52, 0, 0x20924001, 52, 32, 1, 40, 0, 0)
struct.pack_into('<IIIIIIII', elf, 52, 1, 4096, 0x100000, 0x100000, 4096, 4096, 7, 4096)
struct.pack_into('<7I', elf, 4096, 0x3c081200, 0x340900ff, 0xfd0900e0,
                 0x34090080, 0xfd090000, 0x1000fffa, 0)
ps2 = image(b'PLAYSTATION', {20: [(b'SYSTEM.CNF;1', 23, b'BOOT2 = cdrom0:\\TEST.ELF;1\r\nVER = 1.00\r\nVMODE = NTSC\r\n'),
                                (b'TEST.ELF;1', 24, elf)]})
compress('ps2', ps2)
compress('dvd', ps2, True)
dc = image(b'SEGA SEGAKATANA', {20: [(b'1ST_READ.BIN;1', 24, b'\xfe\xaf\x09\x00')]})
dc[:16] = b'SEGA SEGAKATANA '
# Run the position-independent framebuffer test directly in the IP.BIN bootstrap.
bootstrap = (root/'test.elf').read_bytes()[0x100:-40]
dc[0x300:0x300+len(bootstrap)] = bootstrap
dc[0x60:0x70] = b'1ST_READ.BIN    '
compress('dc', dc)
subprocess.run(['chdman', 'createcd', '-i', str(root/'saturn'/'saturn.cue'), '-o', str(root/'saturn.chd'), '-f'], check=True)
# XDVDFS root with the executable in a child entry. The two consoles share the descriptor.
xbox = bytearray(64 * sector)
xbox[32 * sector:32 * sector + 20] = b'MICROSOFT*XBOX*MEDIA'
struct.pack_into('<II', xbox, 32 * sector + 20, 33, sector)
struct.pack_into('<HHIIBB4s', xbox, 33 * sector, 0, 5, 35, 4, 0, 4, b'data')
struct.pack_into('<HHIIBB11s', xbox, 33 * sector + 20, 0, 0, 34, sector, 0, 11, b'DEFAULT.XBE')
xbox[34 * sector:34 * sector + 4] = b'XBEH'
# Put the certificate in a second sector, as a virtual address relative to the XBE base.
struct.pack_into('<I', xbox, 33 * sector + 28, 2 * sector)
struct.pack_into('<I', xbox, 34 * sector + 0x104, 0x10000)
struct.pack_into('<I', xbox, 34 * sector + 0x118, 0x10800)
struct.pack_into('<I', xbox, 35 * sector + 8, 0x4D530004)
compress('xbox', xbox, True)
compress('xbox-cd', xbox)
(root/'xbox.xiso').write_bytes(xbox)
with (root/'full.iso').open('wb') as disc:
    disc.seek(0x18300000)
    disc.write(xbox)
xbox[34 * sector:34 * sector + 4] = b'XEX2'
(root/'bad-xbe.iso').write_bytes(xbox)
xbox[33 * sector + 34:33 * sector + 45] = b'default.xex'
compress('xbox360', xbox, True)
# A cyclic link must terminate even when no executable matches.
struct.pack_into('<H', xbox, 33 * sector + 20, 5)
(root/'cycle.xiso').write_bytes(xbox)
