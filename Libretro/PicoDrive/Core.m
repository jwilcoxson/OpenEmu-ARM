// SPDX-License-Identifier: GPL-2.0-or-later
// Sega 32X: PicoDrive. Upstream turns its recompilers off on macOS, so the SH-2s are interpreted.
#import "LibretroCore.h"
#import "OESega32XSystemResponderClient.h"

OE_EXPORTED_CLASS
@interface OEPicoDriveCore : OELibretroCore <OESega32XSystemResponderClient>
@end

@implementation OEPicoDriveCore

+ (NSDictionary<NSString *, NSString *> *)coreOptions
{
    return @{
        @"picodrive_input1": @"6 button pad",
        @"picodrive_input2": @"6 button pad",
        @"picodrive_aspect": @"4/3",
    };
}

// Games switch between 256 and 320 columns (and PAL's 240 lines), and PicoDrive reports only the current mode.
+ (OEIntSize)minimumBufferSize { return OEIntSizeMake(320, 240); }

- (void)setButton:(OESega32XButton)button player:(NSUInteger)player pressed:(BOOL)pressed
{
    static const unsigned map[OESega32XButtonCount] = {
        [OESega32XButtonUp] = RETRO_DEVICE_ID_JOYPAD_UP, [OESega32XButtonDown] = RETRO_DEVICE_ID_JOYPAD_DOWN,
        [OESega32XButtonLeft] = RETRO_DEVICE_ID_JOYPAD_LEFT, [OESega32XButtonRight] = RETRO_DEVICE_ID_JOYPAD_RIGHT,
        [OESega32XButtonA] = RETRO_DEVICE_ID_JOYPAD_Y, [OESega32XButtonB] = RETRO_DEVICE_ID_JOYPAD_B,
        [OESega32XButtonC] = RETRO_DEVICE_ID_JOYPAD_A, [OESega32XButtonX] = RETRO_DEVICE_ID_JOYPAD_L,
        [OESega32XButtonY] = RETRO_DEVICE_ID_JOYPAD_X, [OESega32XButtonZ] = RETRO_DEVICE_ID_JOYPAD_R,
        [OESega32XButtonStart] = RETRO_DEVICE_ID_JOYPAD_START, [OESega32XButtonMode] = RETRO_DEVICE_ID_JOYPAD_SELECT,
    };
    if (button < OESega32XButtonCount) [self setRetroButton:map[button] port:player - 1 pressed:pressed];
}

- (oneway void)didPushSega32XButton:(OESega32XButton)b forPlayer:(NSUInteger)p { [self setButton:b player:p pressed:YES]; }
- (oneway void)didReleaseSega32XButton:(OESega32XButton)b forPlayer:(NSUInteger)p { [self setButton:b player:p pressed:NO]; }

@end
