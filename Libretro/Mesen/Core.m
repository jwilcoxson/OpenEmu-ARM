// SPDX-License-Identifier: GPL-3.0-or-later
// NES and Famicom: Mesen's libretro core.
#import "LibretroCore.h"
#import "OENESSystemResponderClient.h"

OE_EXPORTED_CLASS
@interface OEMesenCore : OELibretroCore <OENESSystemResponderClient>
@end

@implementation OEMesenCore

- (void)setButton:(OENESButton)button player:(NSUInteger)player pressed:(BOOL)pressed
{
    static const unsigned map[OENESButtonCount] = {
        [OENESButtonUp] = RETRO_DEVICE_ID_JOYPAD_UP, [OENESButtonDown] = RETRO_DEVICE_ID_JOYPAD_DOWN,
        [OENESButtonLeft] = RETRO_DEVICE_ID_JOYPAD_LEFT, [OENESButtonRight] = RETRO_DEVICE_ID_JOYPAD_RIGHT,
        [OENESButtonA] = RETRO_DEVICE_ID_JOYPAD_A, [OENESButtonB] = RETRO_DEVICE_ID_JOYPAD_B,
        [OENESButtonStart] = RETRO_DEVICE_ID_JOYPAD_START, [OENESButtonSelect] = RETRO_DEVICE_ID_JOYPAD_SELECT,
    };
    if (button < OENESButtonCount) [self setRetroButton:map[button] port:player - 1 pressed:pressed];
}

- (oneway void)didPushNESButton:(OENESButton)b forPlayer:(NSUInteger)p { [self setButton:b player:p pressed:YES]; }
- (oneway void)didReleaseNESButton:(OENESButton)b forPlayer:(NSUInteger)p { [self setButton:b player:p pressed:NO]; }
// The Zapper isn't wired up; only gamepads.
- (oneway void)didTriggerGunAtPoint:(OEIntPoint)point {}
- (oneway void)didReleaseTrigger {}
- (oneway void)mouseMovedAtPoint:(OEIntPoint)point {}
- (oneway void)rightMouseDownAtPoint:(OEIntPoint)point {}
- (oneway void)rightMouseUp {}

@end
