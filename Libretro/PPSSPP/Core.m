// SPDX-License-Identifier: GPL-3.0-or-later
#import "LibretroCore.h"
#import "OEPSPSystemResponderClient.h"

OE_EXPORTED_CLASS
@interface OEPPSSPPCore : OELibretroCore <OEPSPSystemResponderClient>
@end

@implementation OEPPSSPPCore

+ (BOOL)usesOpenGL { return YES; }

+ (NSDictionary<NSString *, NSString *> *)coreOptions
{
    return @{@"ppsspp_backend": @"auto", @"ppsspp_cpu_core": @"JIT",
             @"ppsspp_internal_resolution": @"960x544"};
}

// PPSSPP reads its fonts, flash0 and compatibility database from <system>/PPSSPP.
- (NSString *)prepareSystemDirectoryWithError:(NSError **)error
{
    return [NSBundle bundleForClass:self.class].resourcePath;
}

- (void)setButton:(OEPSPButton)button player:(NSUInteger)player pressed:(BOOL)pressed
{
    static const unsigned map[OEPSPButtonCount] = {
        [OEPSPButtonUp] = RETRO_DEVICE_ID_JOYPAD_UP, [OEPSPButtonDown] = RETRO_DEVICE_ID_JOYPAD_DOWN,
        [OEPSPButtonLeft] = RETRO_DEVICE_ID_JOYPAD_LEFT, [OEPSPButtonRight] = RETRO_DEVICE_ID_JOYPAD_RIGHT,
        [OEPSPButtonTriangle] = RETRO_DEVICE_ID_JOYPAD_X, [OEPSPButtonCircle] = RETRO_DEVICE_ID_JOYPAD_A,
        [OEPSPButtonCross] = RETRO_DEVICE_ID_JOYPAD_B, [OEPSPButtonSquare] = RETRO_DEVICE_ID_JOYPAD_Y,
        [OEPSPButtonL1] = RETRO_DEVICE_ID_JOYPAD_L, [OEPSPButtonR1] = RETRO_DEVICE_ID_JOYPAD_R,
        [OEPSPButtonStart] = RETRO_DEVICE_ID_JOYPAD_START, [OEPSPButtonSelect] = RETRO_DEVICE_ID_JOYPAD_SELECT
    };
    if (player != 1 || (unsigned)button >= OEPSPButtonCount) return;
    if (button >= OEPSPAnalogUp && button <= OEPSPAnalogRight)
        [self didMovePSPJoystickDirection:button withValue:pressed forPlayer:player];
    else
        [self setRetroButton:map[button] port:0 pressed:pressed];
}

- (oneway void)didPushPSPButton:(OEPSPButton)b forPlayer:(NSUInteger)p
{ [self setButton:b player:p pressed:YES]; }

- (oneway void)didReleasePSPButton:(OEPSPButton)b forPlayer:(NSUInteger)p
{ [self setButton:b player:p pressed:NO]; }

- (oneway void)didMovePSPJoystickDirection:(OEPSPButton)b withValue:(CGFloat)v forPlayer:(NSUInteger)p
{
    if (p != 1 || b < OEPSPAnalogUp || b > OEPSPAnalogRight) return;
    unsigned axis = b <= OEPSPAnalogDown ? RETRO_DEVICE_ID_ANALOG_Y : RETRO_DEVICE_ID_ANALOG_X;
    [self setRetroAxis:axis index:RETRO_DEVICE_INDEX_ANALOG_LEFT port:0
              positive:(b == OEPSPAnalogDown || b == OEPSPAnalogRight) value:v];
}
@end
