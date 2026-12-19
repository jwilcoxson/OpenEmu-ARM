// SPDX-License-Identifier: BSD-3-Clause
// Original Xbox discs: XISO images (extract-xiso), full disc images and CHDs of either. A game's
// XDVDFS volume descriptor, "MICROSOFT*XBOX*MEDIA", is at sector 32 of its game partition, which
// starts at the image's beginning in an XISO and further in on a full disc (as xemu looks for it).
#import "OEXboxSystemController.h"
#import "../OECHD.h"

static const uint64_t OEXboxPartitions[] = {0, 0x18300000 /* XGD1 */, 0xFD90000 /* XGD2 */, 0x2080000 /* XGD3 */};
static const char OEXboxMagic[] = "MICROSOFT*XBOX*MEDIA";

@implementation OEXboxSystemController

- (OEFileSupport)canHandleFile:(__kindof OEFile *)file
{
    NSString *extension = file.fileExtension.lowercaseString;
    if ([extension isEqualToString:@"chd"]) return OECHDSupport(file.fileURL, OECHDXbox);
    if (![extension isEqualToString:@"iso"] && ![extension isEqualToString:@"xiso"]) return OEFileSupportNo;

    NSFileHandle *handle = [NSFileHandle fileHandleForReadingFromURL:file.fileURL error:nil];
    if (!handle) return OEFileSupportNo;
    OEFileSupport support = OEFileSupportNo;
    for (size_t i = 0; i < sizeof(OEXboxPartitions) / sizeof(*OEXboxPartitions); ++i) {
        if (![handle seekToOffset:OEXboxPartitions[i] + 32 * 2048 error:nil]) continue;
        NSData *data = [handle readDataUpToLength:sizeof(OEXboxMagic) - 1 error:nil];
        if (data.length == sizeof(OEXboxMagic) - 1 && !memcmp(data.bytes, OEXboxMagic, data.length)) {
            support = OEFileSupportYes;
            break;
        }
    }
    [handle closeFile];
    return support;
}

@end
