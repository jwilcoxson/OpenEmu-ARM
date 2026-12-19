// SPDX-License-Identifier: BSD-3-Clause
#import "OEXboxSystemResponder.h"

@implementation OEXboxSystemResponder
@dynamic client;

+ (Protocol *)gameSystemResponderClientProtocol
{
    return @protocol(OEXboxSystemResponderClient);
}

- (void)changeAnalogEmulatorKey:(OESystemKey *)key value:(CGFloat)value
{
    [self.client didMoveXboxJoystickDirection:(OEXboxButton)key.key withValue:value forPlayer:key.player];
}

- (void)pressEmulatorKey:(OESystemKey *)key
{
    [self.client didPushXboxButton:(OEXboxButton)key.key forPlayer:key.player];
}

- (void)releaseEmulatorKey:(OESystemKey *)key
{
    [self.client didReleaseXboxButton:(OEXboxButton)key.key forPlayer:key.player];
}

@end
