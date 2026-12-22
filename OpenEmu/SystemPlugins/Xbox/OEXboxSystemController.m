// SPDX-License-Identifier: BSD-3-Clause
// Original Xbox discs: XISO images (extract-xiso), full disc images and CHDs of either. A game's
// XDVDFS volume descriptor, "MICROSOFT*XBOX*MEDIA", is at sector 32 of its game partition, which
// starts at the image's beginning in an XISO and further in on a full disc (as xemu looks for it).
#import "OEXboxSystemController.h"
#import "../OECHD.h"

@implementation OEXboxSystemController

static OEFileSupport XboxSupport(OEFile *file, uint32_t *titleID)
{
    NSString *extension = file.fileExtension.lowercaseString;
    if ([extension isEqualToString:@"chd"]) {
        OECHDSystem system = OECHDIdentify(file.fileURL, titleID);
        if (system == OECHDUnknown) return OEFileSupportUncertain;
        return system == OECHDXbox ? OEFileSupportYes : OEFileSupportNo;
    }
    if (![extension isEqualToString:@"iso"] && ![extension isEqualToString:@"xiso"]) return OEFileSupportNo;

    NSFileHandle *handle = [NSFileHandle fileHandleForReadingFromURL:file.fileURL error:nil];
    if (!handle) return OEFileSupportNo;
    OEXboxDiscKind kind = OEXboxIdentify(titleID, ^BOOL(uint64_t sector, uint8_t *destination) {
        if (![handle seekToOffset:sector * 2048 error:nil]) return NO;
        NSData *data = [handle readDataUpToLength:2048 error:nil];
        if (data.length != 2048) return NO;
        memcpy(destination, data.bytes, 2048);
        return YES;
    });
    [handle closeFile];
    return kind == OEXboxOriginal ? OEFileSupportYes : OEFileSupportNo;
}

- (OEFileSupport)canHandleFile:(__kindof OEFile *)file
{
    return XboxSupport(file, NULL);
}

- (NSString *)serialLookupForFile:(__kindof OEFile *)file
{
    uint32_t titleID = 0;
    if (XboxSupport(file, &titleID) != OEFileSupportYes || !titleID) return nil;
    unsigned a = titleID >> 24, b = (titleID >> 16) & 255;
    if (a < 'A' || a > 'Z' || b < 'A' || b > 'Z') return nil;
    return [NSString stringWithFormat:@"%c%c-%03u", a, b, titleID & 0xffff];
}

@end
