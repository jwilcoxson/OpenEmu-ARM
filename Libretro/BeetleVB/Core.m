// SPDX-License-Identifier: GPL-2.0-or-later
// Virtual Boy: Beetle VB (Mednafen). Shows the left eye's picture in red, without glasses.
#import "LibretroCore.h"
#import "OEVBSystemResponderClient.h"

OE_EXPORTED_CLASS
@interface OEBeetleVBCore : OELibretroCore <OEVBSystemResponderClient>
@end

@implementation OEBeetleVBCore

+ (NSDictionary<NSString *, NSString *> *)coreOptions
{
    return @{
        @"vb_3dmode": @"anaglyph",
        @"vb_anaglyph_preset": @"disabled",   // the right eye's colour is then black
        @"vb_color_mode": @"black & red",
        @"vb_cpu_emulation": @"accurate",
        @"vb_vr": @"disabled",
    };
}

- (void)setButton:(OEVBButton)button player:(NSUInteger)player pressed:(BOOL)pressed
{
    static const unsigned map[OEVBButtonCount] = {
        [OEVBButtonLeftUp] = RETRO_DEVICE_ID_JOYPAD_UP, [OEVBButtonLeftDown] = RETRO_DEVICE_ID_JOYPAD_DOWN,
        [OEVBButtonLeftLeft] = RETRO_DEVICE_ID_JOYPAD_LEFT, [OEVBButtonLeftRight] = RETRO_DEVICE_ID_JOYPAD_RIGHT,
        [OEVBButtonRightUp] = RETRO_DEVICE_ID_JOYPAD_L2, [OEVBButtonRightDown] = RETRO_DEVICE_ID_JOYPAD_L3,
        [OEVBButtonRightLeft] = RETRO_DEVICE_ID_JOYPAD_R2, [OEVBButtonRightRight] = RETRO_DEVICE_ID_JOYPAD_R3,
        [OEVBButtonL] = RETRO_DEVICE_ID_JOYPAD_L, [OEVBButtonR] = RETRO_DEVICE_ID_JOYPAD_R,
        [OEVBButtonA] = RETRO_DEVICE_ID_JOYPAD_A, [OEVBButtonB] = RETRO_DEVICE_ID_JOYPAD_B,
        [OEVBButtonStart] = RETRO_DEVICE_ID_JOYPAD_START, [OEVBButtonSelect] = RETRO_DEVICE_ID_JOYPAD_SELECT,
    };
    if (button < OEVBButtonCount) [self setRetroButton:map[button] port:player - 1 pressed:pressed];
}

- (oneway void)didPushVBButton:(OEVBButton)b forPlayer:(NSUInteger)p { [self setButton:b player:p pressed:YES]; }
- (oneway void)didReleaseVBButton:(OEVBButton)b forPlayer:(NSUInteger)p { [self setButton:b player:p pressed:NO]; }

@end
