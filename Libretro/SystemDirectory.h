// SPDX-License-Identifier: GPL-2.0-or-later
#import <Foundation/Foundation.h>
#include <unistd.h>

// Keep existing user-managed directories. Only refresh a link, never recursively
// remove a path that might contain firmware or other user data.
static BOOL OEEnsureSystemLink(NSString *path, NSString *target, BOOL wantsDirectory, NSError **error)
{
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *linked = [fm destinationOfSymbolicLinkAtPath:path error:nil];
    if ([linked isEqualToString:target]) return YES;
    if (linked) {
        if (unlink(path.fileSystemRepresentation) != 0) {
            if (error) *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:errno
                                               userInfo:@{NSFilePathErrorKey: path}];
            return NO;
        }
    } else {
        BOOL directory = NO;
        if ([fm fileExistsAtPath:path isDirectory:&directory] && directory == wantsDirectory) return YES;
    }
    return [fm createSymbolicLinkAtPath:path withDestinationPath:target error:error];
}

static inline BOOL OEEnsureSystemDirectory(NSString *path, NSString *target, NSError **error)
{
    return OEEnsureSystemLink(path, target, YES, error);
}
