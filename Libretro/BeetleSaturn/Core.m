// SPDX-License-Identifier: GPL-2.0-or-later
// Saturn: Beetle Saturn (Mednafen), interpreted, with its software renderer.
#import "LibretroCore.h"
#import "OESaturnSystemResponderClient.h"
#import "Games.h"

// The core's own device numbers (input.c).
enum {
    OESaturn3DPad = RETRO_DEVICE_SUBCLASS(RETRO_DEVICE_ANALOG, 0),
    OESaturnGun = RETRO_DEVICE_SUBCLASS(RETRO_DEVICE_LIGHTGUN, 0),
};

OE_EXPORTED_CLASS
@interface OEBeetleSaturnCore : OELibretroCore <OESaturnSystemResponderClient>
@end

@implementation OEBeetleSaturnCore {
    BOOL _gun;
    OEIntPoint _aim;
    BOOL _trigger;
}

/// The product number from the disc header OpenEmu stores as hex, or nil.
- (NSString *)productNumber
{
    NSString *hex = self.ROMHeader;
    if (hex.length < 84) return nil;
    NSMutableString *number = [NSMutableString string];
    for (NSUInteger i = 32; i < 42; i++) {
        unsigned value = 0;
        if (![[NSScanner scannerWithString:[hex substringWithRange:NSMakeRange(i * 2, 2)]] scanHexInt:&value]) return nil;
        [number appendFormat:@"%c", (char)value];
    }
    return [number stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

- (NSUInteger)playerCount
{
    NSString *number = [self productNumber];
    return number ? MAX(2u, OESaturnMultitapGames()[number].unsignedIntegerValue) : 2;
}

- (NSDictionary<NSString *, NSString *> *)gameOptions
{
    // The adaptor's manual: port 2 for 3 to 7 players, both ports for more.
    NSUInteger players = [self playerCount];
    return @{
        @"beetle_saturn_multitap_port1": players > 7 ? @"enabled" : @"disabled",
        @"beetle_saturn_multitap_port2": players > 2 ? @"enabled" : @"disabled",
    };
}

- (void)didLoadGame
{
    NSString *number = [self productNumber];
    _gun = number && [OESaturnGunGames() containsObject:number];
    BOOL analog = number && [OESaturn3DPadGames() containsObject:number];
    for (unsigned port = 0; port < OELibretroPorts; port++)
        retro_set_controller_port_device(port, analog ? OESaturn3DPad : port == 0 && _gun ? OESaturnGun : RETRO_DEVICE_JOYPAD);
}

- (void)setButton:(OESaturnButton)button player:(NSUInteger)player pressed:(BOOL)pressed
{
    static const int map[OESaturnButtonCount] = {
        [OESaturnButtonUp] = RETRO_DEVICE_ID_JOYPAD_UP, [OESaturnButtonDown] = RETRO_DEVICE_ID_JOYPAD_DOWN,
        [OESaturnButtonLeft] = RETRO_DEVICE_ID_JOYPAD_LEFT, [OESaturnButtonRight] = RETRO_DEVICE_ID_JOYPAD_RIGHT,
        [OESaturnButtonA] = RETRO_DEVICE_ID_JOYPAD_B, [OESaturnButtonB] = RETRO_DEVICE_ID_JOYPAD_A,
        [OESaturnButtonC] = RETRO_DEVICE_ID_JOYPAD_R, [OESaturnButtonX] = RETRO_DEVICE_ID_JOYPAD_Y,
        [OESaturnButtonY] = RETRO_DEVICE_ID_JOYPAD_X, [OESaturnButtonZ] = RETRO_DEVICE_ID_JOYPAD_L,
        [OESaturnButtonL] = RETRO_DEVICE_ID_JOYPAD_L2, [OESaturnButtonR] = RETRO_DEVICE_ID_JOYPAD_R2,
        [OESaturnButtonStart] = RETRO_DEVICE_ID_JOYPAD_START,
        [OESaturnButtonAnalogMode] = RETRO_DEVICE_ID_JOYPAD_SELECT,   // the 3D pad's mode switch
        [OESaturnLeftAnalogUp] = -1, [OESaturnLeftAnalogDown] = -1,
        [OESaturnLeftAnalogLeft] = -1, [OESaturnLeftAnalogRight] = -1,
        [OESaturnAnalogL] = RETRO_DEVICE_ID_JOYPAD_L2, [OESaturnAnalogR] = RETRO_DEVICE_ID_JOYPAD_R2,
    };
    if (button < OESaturnButtonCount && map[button] >= 0)
        [self setRetroButton:(unsigned)map[button] port:player - 1 pressed:pressed];
}

- (oneway void)didPushSaturnButton:(OESaturnButton)b forPlayer:(NSUInteger)p { [self setButton:b player:p pressed:YES]; }
- (oneway void)didReleaseSaturnButton:(OESaturnButton)b forPlayer:(NSUInteger)p { [self setButton:b player:p pressed:NO]; }
- (oneway void)didMoveSaturnJoystickDirection:(OESaturnButton)b withValue:(CGFloat)v forPlayer:(NSUInteger)p
{
    if (b == OESaturnAnalogL || b == OESaturnAnalogR) {
        [self setRetroTrigger:b == OESaturnAnalogL ? RETRO_DEVICE_ID_JOYPAD_L2 : RETRO_DEVICE_ID_JOYPAD_R2 port:p - 1 value:v];
        return;
    }
    if (b < OESaturnLeftAnalogUp || b > OESaturnLeftAnalogRight) return;
    unsigned axis = (b == OESaturnLeftAnalogLeft || b == OESaturnLeftAnalogRight) ? RETRO_DEVICE_ID_ANALOG_X : RETRO_DEVICE_ID_ANALOG_Y;
    [self setRetroAxis:axis index:RETRO_DEVICE_INDEX_ANALOG_LEFT port:p - 1
              positive:b == OESaturnLeftAnalogRight || b == OESaturnLeftAnalogDown value:v];
}

// Light gun: the mouse aims, the left button shoots and the right one reloads.
- (void)aim:(OEIntPoint)point trigger:(BOOL)trigger
{
    _aim = point;
    _trigger = trigger;
    if (_gun) [self setPointer:point pressed:trigger];
}
- (oneway void)mouseMovedAtPoint:(OEIntPoint)point { [self aim:point trigger:_trigger]; }
- (oneway void)leftMouseDownAtPoint:(OEIntPoint)point { [self aim:point trigger:YES]; }
- (oneway void)leftMouseUp { [self aim:_aim trigger:NO]; }
- (oneway void)rightMouseDownAtPoint:(OEIntPoint)point { [self aim:point trigger:_trigger]; if (_gun) [self setGunReload:YES]; }
- (oneway void)rightMouseUp { [self setGunReload:NO]; }

@end
