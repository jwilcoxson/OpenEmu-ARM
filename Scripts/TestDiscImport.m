#import <OpenEmuSystem/OpenEmuSystem.h>

int main(int argc, char **argv)
{
    @autoreleasepool {
        NSString *systems = @(argv[1]);
        NSDictionary *expected = @{@"psx.chd": @"PlayStation", @"ps2.chd": @"PlayStation 2",
                                   @"dvd.chd": @"PlayStation 2", @"dc.chd": @"Dreamcast",
                                   @"saturn.chd": @"Saturn", @"saturn/saturn.cue": @"Saturn",
                                   @"psp.iso": @"PSP", @"psp.cso": @"PSP",
                                   @"xbox.iso": @"Xbox", @"xbox.chd": @"Xbox",
                                   @"xbox-cd.chd": @"Xbox", @"xbox.xiso": @"Xbox", @"full.iso": @"Xbox"};
        for (NSString *name in [NSSet setWithArray:expected.allValues]) {
            NSBundle *bundle = [NSBundle bundleWithPath:[systems stringByAppendingPathComponent:
                [name stringByAppendingPathExtension:@"oesystemplugin"]]];
            OESystemController *controller = [[bundle.principalClass alloc] initWithBundle:bundle];
            if (!controller) return 1;
            if (argc > 3 && [name isEqual:@"Xbox"]) {
                OEFile *game = [OEFile fileWithURL:[NSURL fileURLWithPath:@(argv[3])] error:nil];
                if (!game || ![controller canHandleFileExtension:game.fileExtension] ||
                    [controller canHandleFile:game] != OEFileSupportYes) return 4;
                printf("Verified supplied Xbox disc\n");
            }
            NSArray *rejected = @[@"xbox360.iso", @"xbox360.chd", @"bad-xbe.iso", @"cycle.xiso"];
            for (NSString *file in [expected.allKeys arrayByAddingObjectsFromArray:rejected]) {
                NSURL *url = [NSURL fileURLWithPath:[@(argv[2]) stringByAppendingPathComponent:file]];
                OEFile *disc = [OEFile fileWithURL:url error:nil];
                if (!disc) return 2;
                BOOL matches = [controller canHandleFileExtension:disc.fileExtension] &&
                               [controller canHandleFile:disc] == OEFileSupportYes;
                if (matches != [expected[file] isEqual:name]) {
                    NSLog(@"Unexpected detection of %@ by %@", file, name);
                    return 3;
                }
                if (matches && [name isEqual:@"Xbox"] &&
                    ![[controller serialLookupForFile:disc] isEqual:@"MS-004"]) return 5;
                // OpenVGDB and the core's controller choice both go by this header.
                if (matches && [name isEqual:@"Saturn"] &&
                    ![[controller headerLookupForFile:disc].uppercaseString hasPrefix:@"53454741205345474153415455524E20"]) return 6;
                if (matches) printf("%s -> %s\n", file.UTF8String, name.UTF8String);
            }
        }
    }
    return 0;
}
