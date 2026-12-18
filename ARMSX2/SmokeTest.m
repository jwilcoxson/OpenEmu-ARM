// Loads the ARMSX2 core outside OpenEmu.
//   SmokeTest <core.oecoreplugin> <scratch dir>                    init, Metal target, clean shutdown
//   SmokeTest <core.oecoreplugin> <scratch dir> <bios dir> <game>  boots the game ("-" for the BIOS menu),
//                                                                  checks the picture and a save-state round trip
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <ImageIO/ImageIO.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <OpenEmuBase/OEGameCore.h>

@interface TestPaths : NSObject
@property(copy) NSString *supportDirectoryPath;
@property(copy) NSString *biosDirectoryPath;
@end
@implementation TestPaths
@end

// Non-black pixels in the core's Metal texture, read back through a shared buffer.
static NSUInteger litPixels(id<MTLTexture> texture)
{
    id<MTLDevice> device = texture.device;
    NSUInteger bytesPerRow = texture.width * 4;
    id<MTLBuffer> buffer = [device newBufferWithLength:bytesPerRow * texture.height options:MTLResourceStorageModeShared];
    id<MTLCommandQueue> queue = [device newCommandQueue];
    id<MTLCommandBuffer> cb = [queue commandBuffer];
    id<MTLBlitCommandEncoder> blit = [cb blitCommandEncoder];
    [blit copyFromTexture:texture sourceSlice:0 sourceLevel:0 sourceOrigin:MTLOriginMake(0, 0, 0)
               sourceSize:MTLSizeMake(texture.width, texture.height, 1) toBuffer:buffer destinationOffset:0
      destinationBytesPerRow:bytesPerRow destinationBytesPerImage:bytesPerRow * texture.height];
    [blit endEncoding];
    [cb commit];
    [cb waitUntilCompleted];
    const uint32_t *pixels = buffer.contents;
    // PS2_SNAPSHOT=<file.png> saves the frame, to look at.
    const char *snapshot = getenv("PS2_SNAPSHOT");
    if (snapshot) {
        CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
        CGContextRef ctx = CGBitmapContextCreate(buffer.contents, texture.width, texture.height, 8, bytesPerRow, space,
                                                 kCGImageAlphaNoneSkipFirst | kCGBitmapByteOrder32Little);
        CGImageRef image = CGBitmapContextCreateImage(ctx);
        NSURL *url = [NSURL fileURLWithPath:@(snapshot)];
        CGImageDestinationRef dest = CGImageDestinationCreateWithURL((__bridge CFURLRef)url,
                                                                     (__bridge CFStringRef)UTTypePNG.identifier, 1, NULL);
        CGImageDestinationAddImage(dest, image, NULL);
        CGImageDestinationFinalize(dest);
        CFRelease(dest); CGImageRelease(image); CGContextRelease(ctx); CGColorSpaceRelease(space);
    }
    NSUInteger lit = 0;
    for (NSUInteger i = 0; i < texture.width * texture.height; i++)
        if (pixels[i] & 0x00ffffff) lit++;
    return lit;
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        if (argc != 3 && argc != 5) { fputs("usage: SmokeTest core scratch [bios game]\n", stderr); return 2; }
        TestPaths *paths = [TestPaths new];
        paths.supportDirectoryPath = @(argv[2]);
        paths.biosDirectoryPath = argc == 5 ? @(argv[3]) : [@(argv[2]) stringByAppendingPathComponent:@"no-bios"];
        [NSFileManager.defaultManager createDirectoryAtPath:paths.biosDirectoryPath withIntermediateDirectories:YES
                                                 attributes:nil error:nil];
        NSBundle *bundle = [NSBundle bundleWithPath:@(argv[1])];
        NSError *error = nil;
        if (![bundle loadAndReturnError:&error]) { NSLog(@"%@", error); return 1; }
        OEGameCore *core = [[[bundle classNamed:@"OEARMSX2Core"] alloc] init];
        core.owner = (id)paths;
        if (core.gameCoreRendering != OEGameCoreRenderingMetal2) { puts("Core does not render with Metal"); return 1; }

        // "-" as the game boots the BIOS alone, to its system menu.
        NSString *game = argc == 5 ? @(argv[4]) : [paths.supportDirectoryPath stringByAppendingPathComponent:@"empty.elf"];
        if ([game isEqualToString:@"-"]) game = @"";
        if (argc == 3) [[NSData dataWithBytes:"\x7f" "ELF" length:4] writeToFile:game atomically:YES];
        BOOL loaded = [core loadFileAtPath:game error:&error];
        if (!loaded) {
            NSLog(@"Load failed %@", error);
            return argc == 5;   // without a BIOS, refusing the game is a pass too
        }
        if (!core.metalTexture) { puts("No Metal target"); return 1; }

        // Fifteen seconds at OpenEmu's pace, on a game thread as in OpenEmu: enough for the BIOS to
        // draw its menu or hand over to the game.
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        [NSThread detachNewThreadWithBlock:^{
            // PS2_FRAMES runs longer, for games that take a while to show anything.
            const int frames = getenv("PS2_FRAMES") ? atoi(getenv("PS2_FRAMES")) : 900;
            for (int i = 0; i < frames; ++i) {
                [core executeFrame];
                usleep(1000000 / 60);
            }
            dispatch_semaphore_signal(done);
        }];
        dispatch_semaphore_wait(done, DISPATCH_TIME_FOREVER);
        NSUInteger lit = litPixels(core.metalTexture);
        printf("PS2 %lux%lu target, %lu lit pixels at %.2f Hz\n", core.metalTexture.width, core.metalTexture.height,
               (unsigned long)lit, core.frameInterval);

        BOOL restored = YES;
        if (argc == 5) {
            NSString *state = [paths.supportDirectoryPath stringByAppendingPathComponent:@"test.state"];
            __block BOOL saved = NO, reloaded = NO;
            [core saveStateToFileAtPath:state completionHandler:^(BOOL ok, NSError *e) { saved = ok; if (e) NSLog(@"%@", e); }];
            [core loadStateFromFileAtPath:state completionHandler:^(BOOL ok, NSError *e) { reloaded = ok; if (e) NSLog(@"%@", e); }];
            restored = saved && reloaded;
            puts(restored ? "Restored ARMSX2 state" : "Save state failed");
        }
        [core stopEmulation];
        puts("Stopped cleanly");
        return argc == 5 ? !(restored && lit > 1000) : 0;
    }
}
