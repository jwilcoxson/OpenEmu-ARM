// Read only the disc metadata and ISO boot record needed to route an import.
// The emulator opens the original CHD itself.
#pragma once
#import "Xbox/OEXboxDisc.h"
#import <Foundation/Foundation.h>

typedef NS_ENUM(int, OECHDSystem) {
    OECHDInvalid, OECHDUnknown, OECHDPSX, OECHDPS2, OECHDDreamcast, OECHDXbox, OECHDSaturn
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

static OECHDSystem OECHDIdentifyCD(chd_file *disc, void *buffer, uint32_t *titleID)
{
    // xemu accepts DVD hunks as well as cooked and raw Mode 1 CD frames.
    uint32_t unit = chd_get_header(disc)->unitbytes;
    for (unsigned i = 0; i < 2 && unit >= OECHDSectorStarts[i] + 2048; ++i) {
        unsigned start = OECHDSectorStarts[i];
        OEXboxDiscKind kind = OEXboxIdentify(titleID, ^BOOL(uint64_t lba, uint8_t *destination) {
            if (lba > UINT32_MAX) return NO;
            const uint8_t *data = OECHDSector(disc, buffer, (uint32_t)lba);
            if (!data) return NO;
            memcpy(destination, data + start, 2048);
            return YES;
        });
        if (kind == OEXboxOriginal) return OECHDXbox;
        if (kind == OEXboxUnsupported) return OECHDInvalid; // Avoid the PS2 DVD fallback.
    }
    const uint8_t *sector = OECHDSector(disc, buffer, 0);
    if (!sector) return OECHDInvalid;
    for (unsigned i = 0; i < 3; ++i)
        if (!memcmp(sector + OECHDSectorStarts[i], "SEGA SEGAKATANA", 15)) return OECHDDreamcast;
    for (unsigned i = 0; i < 3; ++i)
        if (!memcmp(sector + OECHDSectorStarts[i], "SEGA SEGASATURN ", 16)) return OECHDSaturn;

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

/// The 256-byte header of a Saturn CHD, which OpenVGDB identifies games by. Nil for other discs.
static NSData *OECHDSaturnHeader(NSURL *url)
{
    chd_file *disc = NULL;
    if (chd_open(url.fileSystemRepresentation, CHD_OPEN_READ, NULL, &disc) != CHDERR_NONE) return nil;
    const chd_header *h = chd_get_header(disc);
    NSData *header = nil;
    if (h->unitbytes >= 2048 && h->hunkbytes && h->hunkbytes <= 16 * 1024 * 1024 &&
        h->hunkbytes % h->unitbytes == 0) {
        void *buffer = malloc(h->hunkbytes);
        const uint8_t *sector = buffer ? OECHDSector(disc, buffer, 0) : NULL;
        for (unsigned i = 0; sector && !header && i < 3; ++i)
            if (!memcmp(sector + OECHDSectorStarts[i], "SEGA SEGASATURN ", 16))
                header = [NSData dataWithBytes:sector + OECHDSectorStarts[i] length:256];
        free(buffer);
    }
    chd_close(disc);
    return header;
}

static OECHDSystem OECHDIdentify(NSURL *url, uint32_t *titleID)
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
        if (buffer) result = OECHDIdentifyCD(disc, buffer, titleID);
        // A DVD that is neither an Xbox disc nor a recognised CD layout is a PlayStation 2 DVD.
        if (result == OECHDUnknown && OECHDHasTag(disc, DVD_METADATA_TAG)) result = OECHDPS2;
        free(buffer);
    }
    chd_close(disc);
    return result;
}
#else
// Xcode-only builds without the optional static disc reader can still ask the user.
static OECHDSystem OECHDIdentify(NSURL *url, uint32_t *titleID) { return OECHDUnknown; }
static NSString *OECHDSerial(NSURL *url) { return nil; }
static NSData *OECHDSaturnHeader(NSURL *url) { return nil; }
#endif

static OEFileSupport OECHDSupport(NSURL *url, OECHDSystem system)
{
    OECHDSystem detected = OECHDIdentify(url, NULL);
    if (detected == OECHDUnknown) return OEFileSupportUncertain;
    return detected == system ? OEFileSupportYes : OEFileSupportNo;
}
