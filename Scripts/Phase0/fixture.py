"""Generate an NROM cartridge. Press NES A to change the red backdrop to green."""
import struct
import sys
from pathlib import Path

code = bytearray.fromhex("""
78 d8 a2 ff 9a a9 00 85 00 85 01 8d 00 20 8d 01 20
2c 02 20 10 fb 2c 02 20 10 fb
""")
loop = 0xc000 + len(code)
# Wait for vblank, latch controller 1, select palette entry based on bit 0.
code += bytes.fromhex("""
2c 02 20 10 fb
a9 01 8d 16 40 a9 00 8d 16 40
ad 16 40 29 01 c5 01 f0 0c 85 01 09 00 f0 06 a5 00 49 01 85 00 a6 00
a9 3f 8d 06 20 a9 00 8d 06 20
a9 16 e0 00 f0 02 a9 2a 8d 07 20
a9 00 8d 06 20 8d 06 20 4c
""") + struct.pack('<H', loop)
prg = code.ljust(16378, b'\0') + struct.pack('<HHH', 0xc000, 0xc000, 0xc000)
Path(sys.argv[1]).write_bytes(b'NES\x1a\x01\x01' + bytes(10) + prg + bytes(8192))
