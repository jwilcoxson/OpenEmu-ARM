// SPDX-License-Identifier: GPL-2.0-or-later
// Xbox: xemu (xemu-libretro), x86 emulated with QEMU's TCG, NV2A over OpenGL.
#import "LibretroCore.h"
#import "SystemDirectory.h"
#import "OEXboxSystemResponderClient.h"

OE_EXPORTED_CLASS
@interface OEXemuCore : OELibretroCore <OEXboxSystemResponderClient>
@end

// The files xemu reads from <system>/xemu (its default names) and their names in OpenEmu's BIOS
// folder (Info.plist's OERequiredFiles).
static NSString *const OEXemuBIOSFiles[][2] = {
    {@"mcpx_1.0.bin", @"mcpx_1.0.bin"},
    {@"Complex_4627v1.03.bin", @"Complex_4627.bin"},
};

@implementation OEXemuCore

+ (BOOL)usesOpenGL { return YES; }
// xemu makes exactly 48000 / 59.94 samples a frame.
+ (BOOL)adaptsAudioRate { return YES; }
+ (NSDictionary<NSString *, NSString *> *)coreOptions
{
    // OpenEmu hands cores OpenGL: macOS has no Vulkan with the geometry shaders xemu's renderer needs.
    // Twice the Xbox's resolution (1280x960 for a 640x480 game). The half-pixel offset lines
    // full-screen passes up with the larger target; without it Fable has garbage at two edges.
    return @{
        @"xemu_renderer": @"OpenGL",
        @"xemu_surface_scale": @"2",
        @"xemu_half_pixel_offset": @"enabled",
    };
}

// xemu reads the boot ROM and flash BIOS from <system>/xemu and writes the hard disk image
// (xbox_hdd.qcow2, a ready-made one the first time), the EEPROM and per-game caches next to them.
// That folder is the core's own, under its support directory; the BIOS files are links into
// OpenEmu's BIOS folder, where the BIOS import puts them.
- (NSString *)prepareSystemDirectoryWithError:(NSError **)error
{
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *system = [self.supportDirectoryPath stringByAppendingPathComponent:@"system"];
    NSString *xemu = [system stringByAppendingPathComponent:@"xemu"];
    if (![fm createDirectoryAtPath:xemu withIntermediateDirectories:YES attributes:nil error:error]) return nil;
    for (size_t i = 0; i < sizeof(OEXemuBIOSFiles) / sizeof(*OEXemuBIOSFiles); ++i) {
        NSString *link = [xemu stringByAppendingPathComponent:OEXemuBIOSFiles[i][0]];
        NSString *target = [self.biosDirectoryPath stringByAppendingPathComponent:OEXemuBIOSFiles[i][1]];
        if (!OEEnsureSystemLink(link, target, NO, error)) return nil;
    }
    return system;
}

- (void)setButton:(OEXboxButton)button player:(NSUInteger)player pressed:(BOOL)pressed
{
    // xemu takes the RetroPad by position: its B/A/Y/X are the Xbox pad's A/B/X/Y, L/R White/Black.
    static const int map[OEXboxButtonCount] = {
        [OEXboxButtonUp] = RETRO_DEVICE_ID_JOYPAD_UP, [OEXboxButtonDown] = RETRO_DEVICE_ID_JOYPAD_DOWN,
        [OEXboxButtonLeft] = RETRO_DEVICE_ID_JOYPAD_LEFT, [OEXboxButtonRight] = RETRO_DEVICE_ID_JOYPAD_RIGHT,
        [OEXboxButtonA] = RETRO_DEVICE_ID_JOYPAD_B, [OEXboxButtonB] = RETRO_DEVICE_ID_JOYPAD_A,
        [OEXboxButtonX] = RETRO_DEVICE_ID_JOYPAD_Y, [OEXboxButtonY] = RETRO_DEVICE_ID_JOYPAD_X,
        [OEXboxButtonWhite] = RETRO_DEVICE_ID_JOYPAD_L, [OEXboxButtonBlack] = RETRO_DEVICE_ID_JOYPAD_R,
        [OEXboxButtonLeftTrigger] = RETRO_DEVICE_ID_JOYPAD_L2, [OEXboxButtonRightTrigger] = RETRO_DEVICE_ID_JOYPAD_R2,
        [OEXboxButtonLeftThumb] = RETRO_DEVICE_ID_JOYPAD_L3, [OEXboxButtonRightThumb] = RETRO_DEVICE_ID_JOYPAD_R3,
        [OEXboxButtonStart] = RETRO_DEVICE_ID_JOYPAD_START, [OEXboxButtonBack] = RETRO_DEVICE_ID_JOYPAD_SELECT,
        [OEXboxLeftAnalogUp ... OEXboxRightAnalogRight] = -1,
    };
    if (button == OEXboxButtonLeftTrigger || button == OEXboxButtonRightTrigger) {
        [self setRetroTrigger:(unsigned)map[button] port:player - 1 value:pressed];
        return;
    }
    if (button < OEXboxButtonCount && map[button] >= 0)
        [self setRetroButton:(unsigned)map[button] port:player - 1 pressed:pressed];
}

- (oneway void)didPushXboxButton:(OEXboxButton)b forPlayer:(NSUInteger)p { [self setButton:b player:p pressed:YES]; }
- (oneway void)didReleaseXboxButton:(OEXboxButton)b forPlayer:(NSUInteger)p { [self setButton:b player:p pressed:NO]; }
- (oneway void)didMoveXboxJoystickDirection:(OEXboxButton)b withValue:(CGFloat)v forPlayer:(NSUInteger)p
{
    if (b == OEXboxButtonLeftTrigger || b == OEXboxButtonRightTrigger) {
        [self setRetroTrigger:b == OEXboxButtonLeftTrigger ? RETRO_DEVICE_ID_JOYPAD_L2 : RETRO_DEVICE_ID_JOYPAD_R2
                         port:p - 1 value:v];
        return;
    }
    if (b < OEXboxLeftAnalogUp || b > OEXboxRightAnalogRight) return;
    BOOL left = b <= OEXboxLeftAnalogRight;
    OEXboxButton d = left ? b : b - (OEXboxRightAnalogUp - OEXboxLeftAnalogUp);
    unsigned axis = (d == OEXboxLeftAnalogLeft || d == OEXboxLeftAnalogRight) ? RETRO_DEVICE_ID_ANALOG_X : RETRO_DEVICE_ID_ANALOG_Y;
    [self setRetroAxis:axis index:left ? RETRO_DEVICE_INDEX_ANALOG_LEFT : RETRO_DEVICE_INDEX_ANALOG_RIGHT port:p - 1
              positive:d == OEXboxLeftAnalogRight || d == OEXboxLeftAnalogDown value:v];
}

@end
