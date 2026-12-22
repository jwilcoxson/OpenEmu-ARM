// SPDX-License-Identifier: BSD-3-Clause
#pragma once
#import <Foundation/Foundation.h>

typedef NS_ENUM(int, OEXboxDiscKind) { OEXboxAbsent, OEXboxUnsupported, OEXboxOriginal };
typedef BOOL (^OEXboxReadSector)(uint64_t sector, uint8_t *destination);

static uint32_t OEXboxLE32(const uint8_t *bytes)
{
    uint32_t value;
    memcpy(&value, bytes, sizeof(value));
    return CFSwapInt32LittleToHost(value);
}

// Xbox 360 uses the same XDVDFS signature. Require a root default.xbe with an XBE header.
// Directory children are offsets in four-byte units, relative to the root directory.
static OEXboxDiscKind OEXboxIdentify(uint32_t *titleID, OEXboxReadSector readSector)
{
    static const uint32_t partitions[] = {0, 0x18300000 / 2048, 0xFD90000 / 2048, 0x2080000 / 2048};
    uint8_t sector[2048];
    OEXboxDiscKind result = OEXboxAbsent;
    for (unsigned i = 0; i < sizeof(partitions) / sizeof(*partitions); ++i) {
        uint64_t base = partitions[i];
        if (!readSector(base + 32, sector) || memcmp(sector, "MICROSOFT*XBOX*MEDIA", 20)) continue;
        result = OEXboxUnsupported;
        uint64_t root = base + OEXboxLE32(sector + 20);
        uint32_t size = OEXboxLE32(sector + 24);
        if (!size || size > 16 * 1024 * 1024) continue;
        // A 16-bit child offset limits the reachable entries to the first 256 KiB.
        NSMutableData *directory = [NSMutableData dataWithLength:MIN((size + 2047) / 2048, 129u) * 2048];
        uint8_t *bytes = directory.mutableBytes;
        NSUInteger loaded = 0;
        while (loaded < directory.length && readSector(root + loaded / 2048, bytes + loaded))
            loaded += 2048;
        uint32_t limit = (uint32_t)MIN(loaded, size);
        uint16_t stack[256] = {0};
        unsigned depth = 1;
        uint8_t visited[8192] = {0};
        while (depth) {
            unsigned index = stack[--depth];
            if (visited[index / 8] & (1u << (index % 8))) continue;
            visited[index / 8] |= 1u << (index % 8);
            unsigned offset = index * 4;
            if (offset + 14 > limit) continue;
            const uint8_t *entry = bytes + offset;
            if (offset + 14 + entry[13] > limit) continue;
            uint64_t executable = base + OEXboxLE32(entry + 4);
            uint32_t length = OEXboxLE32(entry + 8);
            if (!(entry[12] & 0x10) && entry[13] == 11 &&
                !strncasecmp((const char *)entry + 14, "default.xbe", 11) &&
                length >= 4 && readSector(executable, sector) && !memcmp(sector, "XBEH", 4)) {
                // The XBE header stores the certificate's virtual address. Its title ID
                // is eight bytes into the certificate, independent of disc revision.
                if (titleID && length >= 0x11c) {
                    uint32_t imageBase = OEXboxLE32(sector + 0x104);
                    uint32_t certificate = OEXboxLE32(sector + 0x118);
                    uint64_t offset = (uint64_t)certificate - imageBase + 8;
                    if (certificate >= imageBase && offset + 4 <= length && offset % 4 == 0 &&
                        readSector(executable + offset / 2048, sector))
                        *titleID = OEXboxLE32(sector + offset % 2048);
                }
                return OEXboxOriginal;
            }
            for (unsigned child = 0; child < 4; child += 2) {
                uint16_t next = entry[child] | (entry[child + 1] << 8);
                if (next && next != UINT16_MAX && depth < 256) stack[depth++] = next;
            }
        }
    }
    return result;
}
