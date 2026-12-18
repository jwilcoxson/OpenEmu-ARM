// SPDX-License-Identifier: GPL-2.0-or-later
// Nintendo 64: Mupen64Plus-Next with GLideN64 over OpenGL.
#import "LibretroCore.h"
#import "OEN64SystemResponderClient.h"

OE_EXPORTED_CLASS
@interface OEMupen64PlusNextCore : OELibretroCore <OEN64SystemResponderClient>
@end

@implementation OEMupen64PlusNextCore

+ (BOOL)usesOpenGL { return YES; }
+ (NSDictionary<NSString *, NSString *> *)coreOptions
{
    return @{
        @"mupen64plus-cpucore": @"cached_interpreter",   // no dynarec on macOS
        @"mupen64plus-rdp-plugin": @"gliden64",
        @"mupen64plus-rsp-plugin": @"hle",
        @"mupen64plus-43screensize": @"640x480",
        @"mupen64plus-pak1": @"memory",
        @"mupen64plus-pak2": @"none",
        @"mupen64plus-pak3": @"none",
        @"mupen64plus-pak4": @"none",
    };
}

- (void)setButton:(OEN64Button)button player:(NSUInteger)player pressed:(BOOL)pressed
{
    NSUInteger port = player - 1;
    switch (button) {
        // The C buttons are the right stick, pushed all the way.
        case OEN64ButtonCUp:    [self setRetroAxis:RETRO_DEVICE_ID_ANALOG_Y index:RETRO_DEVICE_INDEX_ANALOG_RIGHT port:port positive:NO value:pressed]; return;
        case OEN64ButtonCDown:  [self setRetroAxis:RETRO_DEVICE_ID_ANALOG_Y index:RETRO_DEVICE_INDEX_ANALOG_RIGHT port:port positive:YES value:pressed]; return;
        case OEN64ButtonCLeft:  [self setRetroAxis:RETRO_DEVICE_ID_ANALOG_X index:RETRO_DEVICE_INDEX_ANALOG_RIGHT port:port positive:NO value:pressed]; return;
        case OEN64ButtonCRight: [self setRetroAxis:RETRO_DEVICE_ID_ANALOG_X index:RETRO_DEVICE_INDEX_ANALOG_RIGHT port:port positive:YES value:pressed]; return;
        default: break;
    }
    static const int map[OEN64ButtonCount] = {
        [OEN64ButtonDPadUp] = RETRO_DEVICE_ID_JOYPAD_UP, [OEN64ButtonDPadDown] = RETRO_DEVICE_ID_JOYPAD_DOWN,
        [OEN64ButtonDPadLeft] = RETRO_DEVICE_ID_JOYPAD_LEFT, [OEN64ButtonDPadRight] = RETRO_DEVICE_ID_JOYPAD_RIGHT,
        [OEN64ButtonA] = RETRO_DEVICE_ID_JOYPAD_B, [OEN64ButtonB] = RETRO_DEVICE_ID_JOYPAD_Y,
        [OEN64ButtonL] = RETRO_DEVICE_ID_JOYPAD_L, [OEN64ButtonR] = RETRO_DEVICE_ID_JOYPAD_R,
        [OEN64ButtonZ] = RETRO_DEVICE_ID_JOYPAD_L2, [OEN64ButtonStart] = RETRO_DEVICE_ID_JOYPAD_START,
        [OEN64ButtonCUp] = -1, [OEN64ButtonCDown] = -1, [OEN64ButtonCLeft] = -1, [OEN64ButtonCRight] = -1,
        [OEN64AnalogUp] = -1, [OEN64AnalogDown] = -1, [OEN64AnalogLeft] = -1, [OEN64AnalogRight] = -1,
    };
    if (button < OEN64ButtonCount && map[button] >= 0) [self setRetroButton:(unsigned)map[button] port:port pressed:pressed];
}

- (oneway void)didPushN64Button:(OEN64Button)b forPlayer:(NSUInteger)p { [self setButton:b player:p pressed:YES]; }
- (oneway void)didReleaseN64Button:(OEN64Button)b forPlayer:(NSUInteger)p { [self setButton:b player:p pressed:NO]; }
- (oneway void)didMoveN64JoystickDirection:(OEN64Button)b withValue:(CGFloat)v forPlayer:(NSUInteger)p
{
    unsigned axis = (b == OEN64AnalogLeft || b == OEN64AnalogRight) ? RETRO_DEVICE_ID_ANALOG_X : RETRO_DEVICE_ID_ANALOG_Y;
    BOOL positive = b == OEN64AnalogRight || b == OEN64AnalogDown;
    if (b >= OEN64AnalogUp && b <= OEN64AnalogRight)
        [self setRetroAxis:axis index:RETRO_DEVICE_INDEX_ANALOG_LEFT port:p - 1 positive:positive value:v];
}

@end
