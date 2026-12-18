// SPDX-License-Identifier: GPL-2.0-or-later
// Dreamcast: Flycast, with its ARM64 dynarec, over OpenGL.
#import "LibretroCore.h"
#import "SystemDirectory.h"
#import "OEDCSystemResponderClient.h"

OE_EXPORTED_CLASS
@interface OEFlycastCore : OELibretroCore <OEDCSystemResponderClient>
@end

@implementation OEFlycastCore

+ (BOOL)usesOpenGL { return YES; }
+ (NSDictionary<NSString *, NSString *> *)coreOptions
{
    // A real BIOS in OpenEmu's BIOS folder (dc_boot.bin, dc_flash.bin) is used when present;
    // otherwise Flycast's HLE BIOS boots the game.
    return @{
        @"reicast_internal_resolution": @"1280x960",
        @"reicast_device_port1_slot1": @"VMU",
        @"reicast_device_port1_slot2": @"Purupuru",
    };
}

// Flycast looks for <system>/dc/dc_boot.bin; point that folder at OpenEmu's BIOS folder.
- (NSString *)prepareSystemDirectoryWithError:(NSError **)error
{
    NSString *system = [self.supportDirectoryPath stringByAppendingPathComponent:@"system"];
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm createDirectoryAtPath:system withIntermediateDirectories:YES attributes:nil error:error]) return nil;
    NSString *dc = [system stringByAppendingPathComponent:@"dc"];
    if (!OEEnsureSystemDirectory(dc, self.biosDirectoryPath, error)) return nil;
    return system;
}

- (void)setButton:(OEDCButton)button player:(NSUInteger)player pressed:(BOOL)pressed
{
    // The Dreamcast pad's A/B/X/Y sit where the RetroPad's B/A/Y/X are.
    static const int map[OEDCButtonCount] = {
        [OEDCButtonUp] = RETRO_DEVICE_ID_JOYPAD_UP, [OEDCButtonDown] = RETRO_DEVICE_ID_JOYPAD_DOWN,
        [OEDCButtonLeft] = RETRO_DEVICE_ID_JOYPAD_LEFT, [OEDCButtonRight] = RETRO_DEVICE_ID_JOYPAD_RIGHT,
        [OEDCButtonA] = RETRO_DEVICE_ID_JOYPAD_B, [OEDCButtonB] = RETRO_DEVICE_ID_JOYPAD_A,
        [OEDCButtonX] = RETRO_DEVICE_ID_JOYPAD_Y, [OEDCButtonY] = RETRO_DEVICE_ID_JOYPAD_X,
        [OEDCButtonStart] = RETRO_DEVICE_ID_JOYPAD_START,
        [OEDCAnalogL] = -1, [OEDCAnalogR] = -1,
        [OEDCAnalogUp] = -1, [OEDCAnalogDown] = -1, [OEDCAnalogLeft] = -1, [OEDCAnalogRight] = -1,
    };
    if (button == OEDCAnalogL || button == OEDCAnalogR) {
        [self setRetroTrigger:button == OEDCAnalogL ? RETRO_DEVICE_ID_JOYPAD_L2 : RETRO_DEVICE_ID_JOYPAD_R2
                         port:player - 1 value:pressed];
        return;
    }
    if (button < OEDCButtonCount && map[button] >= 0) [self setRetroButton:(unsigned)map[button] port:player - 1 pressed:pressed];
}

- (oneway void)didPushDCButton:(OEDCButton)b forPlayer:(NSUInteger)p { [self setButton:b player:p pressed:YES]; }
- (oneway void)didReleaseDCButton:(OEDCButton)b forPlayer:(NSUInteger)p { [self setButton:b player:p pressed:NO]; }
- (oneway void)didMoveDCJoystickDirection:(OEDCButton)b withValue:(CGFloat)v forPlayer:(NSUInteger)p
{
    if (b == OEDCAnalogL || b == OEDCAnalogR) {
        [self setRetroTrigger:b == OEDCAnalogL ? RETRO_DEVICE_ID_JOYPAD_L2 : RETRO_DEVICE_ID_JOYPAD_R2 port:p - 1 value:v];
        return;
    }
    if (b < OEDCAnalogUp || b > OEDCAnalogRight) return;
    unsigned axis = (b == OEDCAnalogLeft || b == OEDCAnalogRight) ? RETRO_DEVICE_ID_ANALOG_X : RETRO_DEVICE_ID_ANALOG_Y;
    [self setRetroAxis:axis index:RETRO_DEVICE_INDEX_ANALOG_LEFT port:p - 1
              positive:b == OEDCAnalogRight || b == OEDCAnalogDown value:v];
}

@end
