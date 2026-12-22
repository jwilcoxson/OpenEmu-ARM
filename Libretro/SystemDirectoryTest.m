// SPDX-License-Identifier: GPL-2.0-or-later
#import "SystemDirectory.h"
#include <assert.h>

int main(int argc, char **argv)
{
    @autoreleasepool {
        assert(argc == 2);
        NSFileManager *fm = NSFileManager.defaultManager;
        NSString *root = @(argv[1]);
        NSString *bios = [root stringByAppendingPathComponent:@"firmware"];
        NSString *marker = [bios stringByAppendingPathComponent:@"keep.bin"];
        NSString *link = [root stringByAppendingPathComponent:@"linked"];
        assert([fm createDirectoryAtPath:bios withIntermediateDirectories:NO attributes:nil error:nil]);
        assert([@"keep" writeToFile:marker atomically:YES encoding:NSUTF8StringEncoding error:nil]);

        assert(OEEnsureSystemDirectory(bios, root, NULL));
        assert(!OEEnsureSystemDirectory(marker, root, NULL));
        assert([[NSString stringWithContentsOfFile:marker encoding:NSUTF8StringEncoding error:nil] isEqual:@"keep"]);

        assert(OEEnsureSystemLink(marker, @"/unused", NO, NULL));
        assert(!OEEnsureSystemLink(bios, marker, NO, NULL));
        assert(OEEnsureSystemLink(link, @"/old-rom", NO, NULL));
        assert(OEEnsureSystemLink(link, marker, NO, NULL));
        assert([[fm destinationOfSymbolicLinkAtPath:link error:nil] isEqual:marker]);
        assert([[NSString stringWithContentsOfFile:link encoding:NSUTF8StringEncoding error:nil] isEqual:@"keep"]);
        assert(OEEnsureSystemDirectory(link, @"/nonexistent/old-firmware", NULL));
        assert(OEEnsureSystemDirectory(link, bios, NULL));
        assert([[fm destinationOfSymbolicLinkAtPath:link error:nil] isEqual:bios]);
        assert(OEEnsureSystemDirectory(link, root, NULL));
        assert([fm fileExistsAtPath:marker]);
        puts("Preserved existing firmware and refreshed stale links");
    }
}
