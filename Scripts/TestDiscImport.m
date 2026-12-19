#import <OpenEmuSystem/OpenEmuSystem.h>

int main(int argc, char **argv)
{
    @autoreleasepool {
        NSString *systems = @(argv[1]);
        NSDictionary *expected = @{@"psx.chd": @"PlayStation", @"ps2.chd": @"PlayStation 2",
                                   @"dvd.chd": @"PlayStation 2", @"dc.chd": @"Dreamcast",
                                   @"psp.iso": @"PSP", @"psp.cso": @"PSP",
                                   @"xbox.iso": @"Xbox", @"xbox.chd": @"Xbox"};
        for (NSString *name in [NSSet setWithArray:expected.allValues]) {
            NSBundle *bundle = [NSBundle bundleWithPath:[systems stringByAppendingPathComponent:
                [name stringByAppendingPathExtension:@"oesystemplugin"]]];
            OESystemController *controller = [[bundle.principalClass alloc] initWithBundle:bundle];
            if (!controller) return 1;
            for (NSString *file in expected) {
                NSURL *url = [NSURL fileURLWithPath:[@(argv[2]) stringByAppendingPathComponent:file]];
                OEFile *disc = [OEFile fileWithURL:url error:nil];
                if (!disc) return 2;
                BOOL matches = [controller canHandleFileExtension:disc.fileExtension] &&
                               [controller canHandleFile:disc] == OEFileSupportYes;
                if (matches != [expected[file] isEqual:name]) {
                    NSLog(@"Unexpected detection of %@ by %@", file, name);
                    return 3;
                }
                if (matches) printf("%s -> %s\n", file.UTF8String, name.UTF8String);
            }
        }
    }
    return 0;
}
