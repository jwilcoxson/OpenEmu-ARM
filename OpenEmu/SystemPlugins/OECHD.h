// Read only the disc metadata and ISO boot record needed to route an import.
// The emulator opens the original CHD itself.
#pragma once
#import <Foundation/Foundation.h>

typedef NS_ENUM(int, OECHDSystem) {
    OECHDInvalid, OECHDUnknown, OECHDPSX, OECHDPS2, OECHDDreamcast, OECHDXbox
};

#if __has_include(<libchdr/chd.h>)
#include <libchdr/chd.h>

static BOOL OECHDHasTag(chd_file *disc, uint32_t tag)
{
    char byte;
    return chd_get_metadata(disc, tag, 0, &byte, 1, NULL, NULL, NULL) == CHDERR_NONE;
}

static const uint8_t *OECHDSector(chd_file *disc, void *buffer, uint32_t sector)
{
    const chd_header *header = chd_get_header(disc);
    uint64_t offset = (uint64_t)sector * header->unitbytes;
    if (offset + header->unitbytes > header->logicalbytes ||
        chd_read(disc, (uint32_t)(offset / header->hunkbytes), buffer) != CHDERR_NONE) return NULL;
    return (const uint8_t *)buffer + offset % header->hunkbytes;
}

static uint32_t OECHDReadLE32(const uint8_t *p)
{
    uint32_t value;
    memcpy(&value, p, sizeof(value));
    return CFSwapInt32LittleToHost(value);
}

// Cooked, raw Mode 1, and raw Mode 2 sectors.
static const unsigned OECHDSectorStarts[] = {0, 16, 24};

/// Walks the ISO 9660 root directory. Returns SYSTEM.CNF's text, or nil; *psxExe is set when the
/// disc has a PSX.EXE (an early PlayStation disc without SYSTEM.CNF) before any SYSTEM.CNF.
static NSString *OECHDSystemConfig(chd_file *disc, void *buffer, BOOL *psxExe)
{
    *psxExe = NO;
    const uint8_t *sector = OECHDSector(disc, buffer, 16);
    if (!sector) return nil;
    const unsigned *starts = OECHDSectorStarts;
    unsigned start = 0;
    for (unsigned i = 0; i < 3; ++i) {
        if (!memcmp(sector + starts[i] + 1, "CD001", 5)) {
            start = starts[i];
            break;
        }
    }
    if (memcmp(sector + start + 1, "CD001", 5) || start + 2048 > chd_get_header(disc)->unitbytes)
        return nil;

    // Read the root directory from the ISO 9660 primary volume descriptor.
    uint32_t root = OECHDReadLE32(sector + start + 158);
    uint32_t bytes = OECHDReadLE32(sector + start + 166);
    for (uint32_t n = 0; n < 32 && n * 2048 < bytes; ++n) {
        sector = OECHDSector(disc, buffer, root + n);
        if (!sector) break;
        const uint8_t *dir = sector + start;
        for (unsigned pos = 0; pos < 2048 && dir[pos]; pos += dir[pos]) {
            const uint8_t *record = dir + pos;
            if (record[0] < 34 || pos + record[0] > 2048 || 33 + record[32] > record[0]) break;
            const char *name = (const char *)record + 33;
            if (record[32] >= 7 && !strncasecmp(name, "PSX.EXE", 7)) { *psxExe = YES; return nil; }
            if (record[32] < 10 || strncasecmp(name, "SYSTEM.CNF", 10)) continue;
            uint32_t fileSector = OECHDReadLE32(record + 2);
            uint32_t length = MIN(2048u, OECHDReadLE32(record + 10));
            sector = OECHDSector(disc, buffer, fileSector);
            if (!sector) return nil;
            return [[NSString alloc] initWithBytes:sector + start length:length
                                          encoding:NSISOLatin1StringEncoding];
        }
    }
    return nil;
}

/// An original Xbox disc: the XDVDFS volume descriptor at sector 32 of the game partition, which
/// starts at the image's beginning (XISO) or, on a full disc image, where xemu looks for it.
static BOOL OECHDIsXbox(chd_file *disc, void *buffer)
{
    static const uint32_t partitions[] = {0, 0x18300000 / 2048, 0xFD90000 / 2048, 0x2080000 / 2048};
    for (unsigned i = 0; i < sizeof(partitions) / sizeof(*partitions); ++i) {
        const uint8_t *sector = OECHDSector(disc, buffer, partitions[i] + 32);
        if (!sector) continue;
        for (unsigned j = 0; j < 3; ++j)
            if (!memcmp(sector + OECHDSectorStarts[j], "MICROSOFT*XBOX*MEDIA", 20)) return YES;
    }
    return NO;
}

static OECHDSystem OECHDIdentifyCD(chd_file *disc, void *buffer)
{
    if (OECHDIsXbox(disc, buffer)) return OECHDXbox;
    const uint8_t *sector = OECHDSector(disc, buffer, 0);
    if (!sector) return OECHDInvalid;
    for (unsigned i = 0; i < 3; ++i)
        if (!memcmp(sector + OECHDSectorStarts[i], "SEGA SEGAKATANA", 15)) return OECHDDreamcast;

    BOOL psxExe;
    NSString *config = OECHDSystemConfig(disc, buffer, &psxExe);
    if (psxExe) return OECHDPSX;
    if ([config.uppercaseString containsString:@"BOOT2"]) return OECHDPS2;
    if ([config.uppercaseString containsString:@"BOOT"]) return OECHDPSX;
    return OECHDUnknown;
}

/// The disc serial of a PlayStation or PlayStation 2 CHD (SLUS-20013), from the boot executable
/// named in SYSTEM.CNF, formatted as the other disc formats' serial lookups format it. Nil when
/// the disc has none.
static NSString *OECHDSerial(NSURL *url)
{
    chd_file *disc = NULL;
    if (chd_open(url.fileSystemRepresentation, CHD_OPEN_READ, NULL, &disc) != CHDERR_NONE) return nil;
    const chd_header *h = chd_get_header(disc);
    NSString *config = nil;
    if (h->unitbytes >= 2048 && h->hunkbytes && h->hunkbytes <= 16 * 1024 * 1024 &&
        h->hunkbytes % h->unitbytes == 0) {
        void *buffer = malloc(h->hunkbytes);
        BOOL psxExe;
        if (buffer) config = OECHDSystemConfig(disc, buffer, &psxExe);
        free(buffer);
    }
    chd_close(disc);
    if (!config) return nil;

    // BOOT2 = cdrom0:\SLUS_200.13;1 (PS2) or BOOT = cdrom:\SCUS_941.54;1 (PlayStation).
    NSRegularExpression *regex = [NSRegularExpression
        regularExpressionWithPattern:@"BOOT2?\\s*=\\s*cdrom0?:\\\\?(?:.*\\\\)?([^;\\s]+)"
                             options:NSRegularExpressionCaseInsensitive error:nil];
    NSTextCheckingResult *match = [regex firstMatchInString:config options:0 range:NSMakeRange(0, config.length)];
    if (!match) return nil;
    NSString *name = [config substringWithRange:[match rangeAtIndex:1]];
    NSMutableString *serial = [[[name componentsSeparatedByCharactersInSet:NSCharacterSet.alphanumericCharacterSet.invertedSet]
                                componentsJoinedByString:@""].uppercaseString mutableCopy];
    if (serial.length < 5) return nil;
    [serial insertString:@"-" atIndex:4];
    return serial;
}

static OECHDSystem OECHDIdentify(NSURL *url)
{
    chd_file *disc = NULL;
    if (chd_open(url.fileSystemRepresentation, CHD_OPEN_READ, NULL, &disc) != CHDERR_NONE)
        return OECHDInvalid;
    const chd_header *h = chd_get_header(disc);
    OECHDSystem result = OECHDInvalid;
    if (OECHDHasTag(disc, GDROM_TRACK_METADATA_TAG) || OECHDHasTag(disc, GDROM_OLD_METADATA_TAG))
        result = OECHDDreamcast;
    else if (h->unitbytes >= 2048 && h->hunkbytes && h->hunkbytes <= 16 * 1024 * 1024 &&
             h->hunkbytes % h->unitbytes == 0 && !OECHDHasTag(disc, HARD_DISK_METADATA_TAG)) {
        void *buffer = malloc(h->hunkbytes);
        if (buffer) result = OECHDIdentifyCD(disc, buffer);
        // A DVD that is neither an Xbox disc nor a recognised CD layout is a PlayStation 2 DVD.
        if (result == OECHDUnknown && OECHDHasTag(disc, DVD_METADATA_TAG)) result = OECHDPS2;
        free(buffer);
    }
    chd_close(disc);
    return result;
}
#else
// Xcode-only builds without the optional static disc reader can still ask the user.
static OECHDSystem OECHDIdentify(NSURL *url) { return OECHDUnknown; }
static NSString *OECHDSerial(NSURL *url) { return nil; }
#endif

static OEFileSupport OECHDSupport(NSURL *url, OECHDSystem system)
{
    OECHDSystem detected = OECHDIdentify(url);
    if (detected == OECHDUnknown) return OEFileSupportUncertain;
    return detected == system ? OEFileSupportYes : OEFileSupportNo;
}
