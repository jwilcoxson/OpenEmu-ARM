#import <Foundation/Foundation.h>
#import <OpenEmuBase/OEGameCore.h>

@interface TestPaths : NSObject
@property(copy) NSString *supportDirectoryPath;
@end
@implementation TestPaths
- (NSString *)biosDirectoryPath { return self.supportDirectoryPath; }
@end

int main(int argc, char **argv)
{
    @autoreleasepool {
        TestPaths *paths = [TestPaths new];
        paths.supportDirectoryPath = @(argv[2]);
        NSBundle *bundle = [NSBundle bundleWithPath:@(argv[1])];
        NSError *error = nil;
        if (![bundle loadAndReturnError:&error]) { NSLog(@"%@", error); return 1; }
        OEGameCore *core = [[[bundle classNamed:@"OEPCSXReARMedCore"] alloc] init];
        core.owner = (id)paths;

        // A minimal PS-X EXE. Enable display and fill VRAM red.
        NSMutableData *exe = [NSMutableData dataWithLength:4096];
        memcpy(exe.mutableBytes, "PS-X EXE", 8);
        uint32_t *words = exe.mutableBytes;
        words[4] = words[6] = 0x80010000;
        words[7] = 2048;
        words[12] = 0x801fff00;
        uint32_t code[] = {
            0x3c081f80, 0x3c090300, 0xad091814,
            0x3c090200, 0x352900ff, 0xad091810, 0xad001810,
            0x3c0901ff, 0x352903ff, 0xad091810, 0x1000ffff, 0
        };
        memcpy(words + 512, code, sizeof(code));
        NSString *path = [paths.supportDirectoryPath stringByAppendingPathComponent:@"PSX.EXE"];
        if (![exe writeToFile:path atomically:YES]) return 1;
        if (argc > 3) path = @(argv[3]);
        if (![core loadFileAtPath:path error:&error]) {
            NSLog(@"Load failed %@", error);
            return 1;
        }
        NSMutableData *frame = [NSMutableData dataWithLength:core.bufferSize.height * core.bytesPerRow];
        const uint32_t *pixels = [core getVideoBufferWithHint:frame.mutableBytes];
        for (int i = 0; i < 20; ++i) [core executeFrame];
        uint32_t color = pixels[100 * core.bufferSize.width + 100];
        printf("PSX frame pixel %08x at %.2f Hz\n", color, core.frameInterval);
        NSData *state = [core serializeStateWithError:&error];
        BOOL restored = state.length && [core deserializeState:state withError:&error];
        [core stopEmulation];
        if (!restored) NSLog(@"Save state failed %@", error);
        if (restored) puts("Restored PCSX-ReARMed state");
        return restored && (color & 0xff0000) && !(color & 0xffff) ? 0 : 1;
    }
}
