// SPDX-License-Identifier: GPL-2.0-or-later
// GameCube and Wii: Dolphin's libretro core, with its ARM64 JIT, over OpenGL.
#import "LibretroCore.h"
#import "SystemDirectory.h"
#import "OEGCSystemResponderClient.h"
#import "OEWiiSystemResponderClient.h"

// Dolphin's libretro device types for a Wii port (Source/Core/DolphinLibretro/Input.cpp).
enum {
    WiimoteNunchuk = (3 << 8) | RETRO_DEVICE_JOYPAD,
    WiimoteClassic = (4 << 8) | RETRO_DEVICE_JOYPAD,
    Wiimote = RETRO_DEVICE_JOYPAD,
};

OE_EXPORTED_CLASS
@interface OEDolphinCore : OELibretroCore <OEGCSystemResponderClient, OEWiiSystemResponderClient> {
    unsigned _wiiDevice[4];
}
@end

@implementation OEDolphinCore

+ (BOOL)usesOpenGL { return YES; }
+ (NSDictionary<NSString *, NSString *> *)coreOptions
{
    return @{
        @"dolphin_renderer": @"Hardware",
        @"dolphin_efb_scale": @"2",
        @"dolphin_ir_mode": @"2",           // the mouse points the Wii Remote
    };
}

// Dolphin reads its data from <system>/dolphin-emu/Sys, which ships inside this bundle.
- (NSString *)prepareSystemDirectoryWithError:(NSError **)error
{
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *system = [self.supportDirectoryPath stringByAppendingPathComponent:@"system"];
    NSString *dolphin = [system stringByAppendingPathComponent:@"dolphin-emu"];
    if (![fm createDirectoryAtPath:dolphin withIntermediateDirectories:YES attributes:nil error:error]) return nil;
    NSString *sys = [dolphin stringByAppendingPathComponent:@"Sys"];
    NSString *bundled = [[NSBundle bundleForClass:self.class].resourcePath stringByAppendingPathComponent:@"Sys"];
    if (!OEEnsureSystemDirectory(sys, bundled, error)) return nil;
    return system;
}

- (BOOL)isWii { return [self.systemIdentifier isEqualToString:@"openemu.system.wii"]; }

- (void)didLoadGame
{
    if (!self.isWii) return;
    for (unsigned port = 0; port < 4; port++) {
        _wiiDevice[port] = WiimoteNunchuk;
        retro_set_controller_port_device(port, WiimoteNunchuk);
    }
}

// MARK: GameCube

- (void)setGCButton:(OEGCButton)button player:(NSUInteger)player pressed:(BOOL)pressed
{
    NSUInteger port = player - 1;
    static const int map[OEGCButtonCount] = {
        [OEGCButtonUp] = RETRO_DEVICE_ID_JOYPAD_UP, [OEGCButtonDown] = RETRO_DEVICE_ID_JOYPAD_DOWN,
        [OEGCButtonLeft] = RETRO_DEVICE_ID_JOYPAD_LEFT, [OEGCButtonRight] = RETRO_DEVICE_ID_JOYPAD_RIGHT,
        [OEGCButtonA] = RETRO_DEVICE_ID_JOYPAD_A, [OEGCButtonB] = RETRO_DEVICE_ID_JOYPAD_B,
        [OEGCButtonX] = RETRO_DEVICE_ID_JOYPAD_X, [OEGCButtonY] = RETRO_DEVICE_ID_JOYPAD_Y,
        [OEGCButtonZ] = RETRO_DEVICE_ID_JOYPAD_R, [OEGCButtonStart] = RETRO_DEVICE_ID_JOYPAD_START,
        [OEGCButtonL] = -1, [OEGCButtonR] = -1,
        [OEGCAnalogUp] = -1, [OEGCAnalogDown] = -1, [OEGCAnalogLeft] = -1, [OEGCAnalogRight] = -1,
        [OEGCAnalogCUp] = -1, [OEGCAnalogCDown] = -1, [OEGCAnalogCLeft] = -1, [OEGCAnalogCRight] = -1,
    };
    if (button == OEGCButtonL || button == OEGCButtonR)
        [self setRetroTrigger:button == OEGCButtonL ? RETRO_DEVICE_ID_JOYPAD_L2 : RETRO_DEVICE_ID_JOYPAD_R2 port:port value:pressed];
    else if (button < OEGCButtonCount && map[button] >= 0)
        [self setRetroButton:(unsigned)map[button] port:port pressed:pressed];
}

- (oneway void)didPushGCButton:(OEGCButton)b forPlayer:(NSUInteger)p { [self setGCButton:b player:p pressed:YES]; }
- (oneway void)didReleaseGCButton:(OEGCButton)b forPlayer:(NSUInteger)p { [self setGCButton:b player:p pressed:NO]; }
- (oneway void)didMoveGCJoystickDirection:(OEGCButton)b withValue:(CGFloat)v forPlayer:(NSUInteger)p
{
    NSUInteger port = p - 1;
    if (b == OEGCButtonL || b == OEGCButtonR) {
        [self setRetroTrigger:b == OEGCButtonL ? RETRO_DEVICE_ID_JOYPAD_L2 : RETRO_DEVICE_ID_JOYPAD_R2 port:port value:v];
        return;
    }
    if (b < OEGCAnalogUp || b > OEGCAnalogCRight) return;
    BOOL cStick = b >= OEGCAnalogCUp;
    OEGCButton d = cStick ? b - (OEGCAnalogCUp - OEGCAnalogUp) : b;
    unsigned axis = (d == OEGCAnalogLeft || d == OEGCAnalogRight) ? RETRO_DEVICE_ID_ANALOG_X : RETRO_DEVICE_ID_ANALOG_Y;
    [self setRetroAxis:axis index:cStick ? RETRO_DEVICE_INDEX_ANALOG_RIGHT : RETRO_DEVICE_INDEX_ANALOG_LEFT port:port
              positive:d == OEGCAnalogRight || d == OEGCAnalogDown value:v];
}

// MARK: Wii

- (void)setWiiDevice:(unsigned)device port:(NSUInteger)port
{
    if (port >= 4 || _wiiDevice[port] == device) return;
    _wiiDevice[port] = device;
    retro_set_controller_port_device((unsigned)port, device);
}

- (void)setWiiButton:(OEWiiButton)button player:(NSUInteger)player value:(CGFloat)value
{
    NSUInteger port = player - 1;
    if (port >= 4) return;
    BOOL pressed = value > 0.5;
    // Classic Controller buttons switch that player to the Classic Controller; Nunchuk ones back.
    if (button >= OEWiiClassicButtonUp && button <= OEWiiClassicButtonHome && pressed)
        [self setWiiDevice:WiimoteClassic port:port];
    else if (button >= OEWiiNunchukAnalogUp && button <= OEWiiNunchukShake && pressed)
        [self setWiiDevice:WiimoteNunchuk port:port];

    #define STICK(idx, ax, pos) [self setRetroAxis:ax index:idx port:port positive:pos value:value]; return
    switch (button) {
        // Wii Remote (Nunchuk layout, Dolphin's descWiimoteNunchuk)
        case OEWiiMoteButtonUp:    [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_UP port:port pressed:pressed]; return;
        case OEWiiMoteButtonDown:  [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_DOWN port:port pressed:pressed]; return;
        case OEWiiMoteButtonLeft:  [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_LEFT port:port pressed:pressed]; return;
        case OEWiiMoteButtonRight: [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_RIGHT port:port pressed:pressed]; return;
        case OEWiiMoteButtonA:     [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_A port:port pressed:pressed]; return;
        case OEWiiMoteButtonB:     [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_B port:port pressed:pressed]; return;
        case OEWiiMoteButton1:     [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_START port:port pressed:pressed]; return;
        case OEWiiMoteButton2:     [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_SELECT port:port pressed:pressed]; return;
        case OEWiiMoteButtonPlus:  [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_R port:port pressed:pressed]; return;
        case OEWiiMoteButtonMinus: [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_L port:port pressed:pressed]; return;
        case OEWiiMoteButtonHome:  [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_R3 port:port pressed:pressed]; return;
        case OEWiiMoteShake:       [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_R2 port:port pressed:pressed]; return;
        case OEWiiMoteTiltLeft:     STICK(RETRO_DEVICE_INDEX_ANALOG_RIGHT, RETRO_DEVICE_ID_ANALOG_X, NO);
        case OEWiiMoteTiltRight:    STICK(RETRO_DEVICE_INDEX_ANALOG_RIGHT, RETRO_DEVICE_ID_ANALOG_X, YES);
        case OEWiiMoteTiltForward:  STICK(RETRO_DEVICE_INDEX_ANALOG_RIGHT, RETRO_DEVICE_ID_ANALOG_Y, NO);
        case OEWiiMoteTiltBackward: STICK(RETRO_DEVICE_INDEX_ANALOG_RIGHT, RETRO_DEVICE_ID_ANALOG_Y, YES);
        case OEWiiNunchukAnalogUp:    STICK(RETRO_DEVICE_INDEX_ANALOG_LEFT, RETRO_DEVICE_ID_ANALOG_Y, NO);
        case OEWiiNunchukAnalogDown:  STICK(RETRO_DEVICE_INDEX_ANALOG_LEFT, RETRO_DEVICE_ID_ANALOG_Y, YES);
        case OEWiiNunchukAnalogLeft:  STICK(RETRO_DEVICE_INDEX_ANALOG_LEFT, RETRO_DEVICE_ID_ANALOG_X, NO);
        case OEWiiNunchukAnalogRight: STICK(RETRO_DEVICE_INDEX_ANALOG_LEFT, RETRO_DEVICE_ID_ANALOG_X, YES);
        case OEWiiNunchukButtonC:  [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_X port:port pressed:pressed]; return;
        case OEWiiNunchukButtonZ:  [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_Y port:port pressed:pressed]; return;
        case OEWiiNunchukShake:    [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_L2 port:port pressed:pressed]; return;
        // Classic Controller (Dolphin's descWiimoteCC)
        case OEWiiClassicButtonUp:    [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_UP port:port pressed:pressed]; return;
        case OEWiiClassicButtonDown:  [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_DOWN port:port pressed:pressed]; return;
        case OEWiiClassicButtonLeft:  [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_LEFT port:port pressed:pressed]; return;
        case OEWiiClassicButtonRight: [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_RIGHT port:port pressed:pressed]; return;
        case OEWiiClassicButtonA:  [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_A port:port pressed:pressed]; return;
        case OEWiiClassicButtonB:  [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_B port:port pressed:pressed]; return;
        case OEWiiClassicButtonX:  [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_X port:port pressed:pressed]; return;
        case OEWiiClassicButtonY:  [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_Y port:port pressed:pressed]; return;
        case OEWiiClassicButtonL:  [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_L2 port:port pressed:pressed]; return;
        case OEWiiClassicButtonR:  [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_R2 port:port pressed:pressed]; return;
        case OEWiiClassicButtonZl: [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_L port:port pressed:pressed]; return;
        case OEWiiClassicButtonZr: [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_R port:port pressed:pressed]; return;
        case OEWiiClassicButtonStart:  [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_START port:port pressed:pressed]; return;
        case OEWiiClassicButtonSelect: [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_SELECT port:port pressed:pressed]; return;
        case OEWiiClassicButtonHome:   [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_R3 port:port pressed:pressed]; return;
        case OEWiiClassicAnalogLUp:    STICK(RETRO_DEVICE_INDEX_ANALOG_LEFT, RETRO_DEVICE_ID_ANALOG_Y, NO);
        case OEWiiClassicAnalogLDown:  STICK(RETRO_DEVICE_INDEX_ANALOG_LEFT, RETRO_DEVICE_ID_ANALOG_Y, YES);
        case OEWiiClassicAnalogLLeft:  STICK(RETRO_DEVICE_INDEX_ANALOG_LEFT, RETRO_DEVICE_ID_ANALOG_X, NO);
        case OEWiiClassicAnalogLRight: STICK(RETRO_DEVICE_INDEX_ANALOG_LEFT, RETRO_DEVICE_ID_ANALOG_X, YES);
        case OEWiiClassicAnalogRUp:    STICK(RETRO_DEVICE_INDEX_ANALOG_RIGHT, RETRO_DEVICE_ID_ANALOG_Y, NO);
        case OEWiiClassicAnalogRDown:  STICK(RETRO_DEVICE_INDEX_ANALOG_RIGHT, RETRO_DEVICE_ID_ANALOG_Y, YES);
        case OEWiiClassicAnalogRLeft:  STICK(RETRO_DEVICE_INDEX_ANALOG_RIGHT, RETRO_DEVICE_ID_ANALOG_X, NO);
        case OEWiiClassicAnalogRRight: STICK(RETRO_DEVICE_INDEX_ANALOG_RIGHT, RETRO_DEVICE_ID_ANALOG_X, YES);
        // Swings have no libretro control; shake stands in for them.
        case OEWiiMoteSwingUp: case OEWiiMoteSwingDown: case OEWiiMoteSwingLeft:
        case OEWiiMoteSwingRight: case OEWiiMoteSwingForward: case OEWiiMoteSwingBackward:
            [self setRetroButton:RETRO_DEVICE_ID_JOYPAD_R2 port:port pressed:pressed]; return;
        default: return;
    }
    #undef STICK
}

- (oneway void)didPushWiiButton:(OEWiiButton)b forPlayer:(NSUInteger)p { [self setWiiButton:b player:p value:1]; }
- (oneway void)didReleaseWiiButton:(OEWiiButton)b forPlayer:(NSUInteger)p { [self setWiiButton:b player:p value:0]; }
- (oneway void)didMoveWiiJoystickDirection:(OEWiiButton)b withValue:(CGFloat)v forPlayer:(NSUInteger)p
{ [self setWiiButton:b player:p value:v]; }
- (void)IRMovedAtPoint:(int)x withValue:(int)y { [self setPointer:OEIntPointMake(x, y) pressed:NO]; }

@end
