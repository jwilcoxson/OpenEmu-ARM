// SPDX-License-Identifier: GPL-3.0-or-later
// Nintendo DS: melonDS DS, with melonDS's ARM64 JIT and software renderer.
#import "LibretroCore.h"
#import "OENDSSystemResponderClient.h"

OE_EXPORTED_CLASS
@interface OEMelonDSCore : OELibretroCore <OENDSSystemResponderClient>
@end

@implementation OEMelonDSCore

+ (NSDictionary<NSString *, NSString *> *)coreOptions
{
    return @{
        @"melonds_console_mode": @"ds",
        @"melonds_jit_enable": @"enabled",
        @"melonds_render_mode": @"software",
        @"melonds_screen_layout1": @"top-bottom",
        @"melonds_touch_mode": @"touch",
        @"melonds_show_cursor": @"touching",
    };
}

- (void)setButton:(OENDSButton)button pressed:(BOOL)pressed
{
    static const int map[OENDSButtonCount] = {
        [OENDSButtonUp] = RETRO_DEVICE_ID_JOYPAD_UP, [OENDSButtonDown] = RETRO_DEVICE_ID_JOYPAD_DOWN,
        [OENDSButtonLeft] = RETRO_DEVICE_ID_JOYPAD_LEFT, [OENDSButtonRight] = RETRO_DEVICE_ID_JOYPAD_RIGHT,
        [OENDSButtonA] = RETRO_DEVICE_ID_JOYPAD_A, [OENDSButtonB] = RETRO_DEVICE_ID_JOYPAD_B,
        [OENDSButtonX] = RETRO_DEVICE_ID_JOYPAD_X, [OENDSButtonY] = RETRO_DEVICE_ID_JOYPAD_Y,
        [OENDSButtonL] = RETRO_DEVICE_ID_JOYPAD_L, [OENDSButtonR] = RETRO_DEVICE_ID_JOYPAD_R,
        [OENDSButtonStart] = RETRO_DEVICE_ID_JOYPAD_START, [OENDSButtonSelect] = RETRO_DEVICE_ID_JOYPAD_SELECT,
        [OENDSButtonMicrophone] = RETRO_DEVICE_ID_JOYPAD_L3,
        [OENDSButtonLid] = -1, [OENDSButtonDebug] = -1,
    };
    if (button < OENDSButtonCount && map[button] >= 0)
        [self setRetroButton:(unsigned)map[button] port:0 pressed:pressed];
}

- (oneway void)didPushNDSButton:(OENDSButton)b forPlayer:(NSUInteger)p { [self setButton:b pressed:YES]; }
- (oneway void)didReleaseNDSButton:(OENDSButton)b forPlayer:(NSUInteger)p { [self setButton:b pressed:NO]; }
- (oneway void)didTouchScreenPoint:(OEIntPoint)point { [self setPointer:point pressed:YES]; }
- (oneway void)didReleaseTouch { [self setPointer:OEIntPointMake(0, 0) pressed:NO]; }

@end
