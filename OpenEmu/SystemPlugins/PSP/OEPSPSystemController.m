/*
 Copyright (c) 2013, OpenEmu Team
 
 Redistribution and use in source and binary forms, with or without
 modification, are permitted provided that the following conditions are met:
     * Redistributions of source code must retain the above copyright
       notice, this list of conditions and the following disclaimer.
     * Redistributions in binary form must reproduce the above copyright
       notice, this list of conditions and the following disclaimer in the
       documentation and/or other materials provided with the distribution.
     * Neither the name of the OpenEmu Team nor the
       names of its contributors may be used to endorse or promote products
       derived from this software without specific prior written permission.
 
 THIS SOFTWARE IS PROVIDED BY OpenEmu Team ''AS IS'' AND ANY
 EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
 WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
 DISCLAIMED. IN NO EVENT SHALL OpenEmu Team BE LIABLE FOR ANY
 DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
 (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
  LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND
 ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
 (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
  SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
 */

#import "OEPSPSystemController.h"
#import <zlib.h>


@implementation OEPSPSystemController

// read header to detect PSP ISO & CSO
- (OEFileSupport)canHandleFile:(__kindof OEFile *)file
{
    if ([file.fileExtension.lowercaseString isEqualToString:@"cso"]) {
        NSString *magic = [file readASCIIStringInRange:NSMakeRange(0, 4)];
        return [magic isEqualToString:@"CISO"] ? OEFileSupportYes : OEFileSupportNo;
    }
    
    NSString *dataString = [file readASCIIStringInRange:NSMakeRange(0x8008, 8)];
    return [dataString isEqualToString:@"PSP GAME"] ? OEFileSupportYes : OEFileSupportNo;
}

- (NSString *)serialLookupForFile:(__kindof OEFile *)file
{
    // Check if it's a CSO file
    NSString *magicDataString = [file readASCIIStringInRange:NSMakeRange(0, 4)];

    if([magicDataString isEqualToString:@"CISO"])
        return [self serialLookupForCSOFile:file];

    NSData *sector = [file readDataInRange:NSMakeRange(0x8000, 2048)];
    NSString *serial = [self serialInVolumeDescriptor:sector];
    if (serial || sector.length != 2048) return serial;

    // Fall back to the product code at the start of UMD_DATA.BIN.
    uint32_t root = 0;
    [sector getBytes:&root range:NSMakeRange(158, sizeof(root))];
    NSData *directory = [file readDataInRange:NSMakeRange((NSUInteger)root * 2048, 2048)];
    const uint8_t *bytes = directory.bytes;
    for (NSUInteger i = 0; i < directory.length && bytes[i]; i += bytes[i]) {
        if (bytes[i] < 34 || i + bytes[i] > directory.length) break;
        if (bytes[i] < 45 || bytes[i + 32] < 12 ||
            strncasecmp((const char *)bytes + i + 33, "UMD_DATA.BIN", 12)) continue;
        uint32_t extent = 0;
        memcpy(&extent, bytes + i + 2, sizeof(extent));
        NSString *code = [file readASCIIStringInRange:NSMakeRange((NSUInteger)extent * 2048, 10)];
        if (code.length == 10 && [code rangeOfString:@"^[A-Z]{4}-[0-9]{5}$"
                                               options:NSRegularExpressionSearch].location != NSNotFound) return code;
    }
    return nil;
}

// PSP UMDs put the product code in the ISO application data area.
- (NSString *)serialInVolumeDescriptor:(NSData *)sector
{
    if (sector.length != 2048) return nil;
    NSString *code = [[NSString alloc] initWithBytes:(const uint8_t *)sector.bytes + 0x373
                                              length:10 encoding:NSASCIIStringEncoding];
    if (code.length != 10 || [code rangeOfString:@"^[A-Z]{4}-[0-9]{5}$"
                                       options:NSRegularExpressionSearch].location == NSNotFound) return nil;
    return code;
}

// Only read the two 32-bit CSO index entries covering sector 16.
- (NSString *)serialLookupForCSOFile:(OEFile *)file
{
    CISO_H header;
    NSData *data = [file readDataInRange:NSMakeRange(0, sizeof(header))];
    if (data.length != sizeof(header)) return nil;
    [data getBytes:&header length:sizeof(header)];
    if (header.block_size != 2048 || header.total_bytes < 17 * 2048 ||
        header.align > 12 || header.ver > 1) return nil;

    uint32_t index[2];
    data = [file readDataInRange:NSMakeRange(sizeof(header) + 16 * sizeof(uint32_t), sizeof(index))];
    if (data.length != sizeof(index)) return nil;
    [data getBytes:index length:sizeof(index)];
    NSUInteger start = (NSUInteger)(index[0] & 0x7fffffff) << header.align;
    NSUInteger end = (NSUInteger)(index[1] & 0x7fffffff) << header.align;
    if (end <= start || end - start > 8192) return nil;
    if (index[0] & 0x80000000)
        return [self serialInVolumeDescriptor:[file readDataInRange:NSMakeRange(start, 2048)]];

    NSData *compressed = [file readDataInRange:NSMakeRange(start, end - start)];
    NSMutableData *sector = [NSMutableData dataWithLength:2048];
    z_stream stream = {0};
    stream.next_in = (Bytef *)compressed.bytes;
    stream.avail_in = (uInt)compressed.length;
    stream.next_out = sector.mutableBytes;
    stream.avail_out = (uInt)sector.length;
    if (inflateInit2(&stream, -MAX_WBITS) != Z_OK) return nil;
    int status = inflate(&stream, Z_FINISH);
    inflateEnd(&stream);
    if (status != Z_STREAM_END || stream.total_out != sector.length) return nil;
    return [self serialInVolumeDescriptor:sector];
}

@end
