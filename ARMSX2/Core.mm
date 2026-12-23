// SPDX-License-Identifier: GPL-3.0-or-later
// OpenEmu adapter for the ARMSX2 PlayStation 2 core (a PCSX2 fork with ARM64 recompilers).
// ARMSX2 is built as its libretro core; this drives it through the retro_* API. The GS renders with
// Metal straight into the texture OpenEmu composites (OEGameCoreRenderingMetal2), registered with
// armsx2_set_metal_target, so no frame is copied through the CPU.
#import <Cocoa/Cocoa.h>
#import <Metal/Metal.h>
#import <OpenEmuBase/OEGameCore.h>
#import <OpenEmuBase/OERingBuffer.h>
#import <OpenGL/gl.h>
#import "OEPS2SystemResponderClient.h"
#include "libretro.h"
#import "../Libretro/SystemDirectory.h"
#import "../Libretro/Rumble.h"

extern "C" void armsx2_set_metal_target(void *texture, unsigned width, unsigned height);
extern "C" void armsx2_set_resources_path(const char *path);
extern "C" int armsx2_boot_status(char *message, size_t size);

// The GS draws a 4:3 picture into this; OpenEmu scales it to the window.
enum { Width = 1280, Height = 960 };

OE_EXPORTED_CLASS
@interface OEARMSX2Core : OEGameCore <OEPS2SystemResponderClient> {
@public
    id<MTLTexture> _target;
    int16_t _buttons[2][16], _axes[2][8];
    NSData *_systemPath;
    double _fps;
    bool _loaded;
}
@end

// OpenEmu hosts one game per helper process. Libretro callbacks have no context.
static __weak OEARMSX2Core *active;

static void logMessage(enum retro_log_level level, const char *fmt, ...)
{
    if (level < RETRO_LOG_WARN) return;
    va_list args;
    va_start(args, fmt);
    NSString *message = [[NSString alloc] initWithFormat:@(fmt) arguments:args];
    va_end(args);
    NSLog(@"[ARMSX2] %@", [message stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet]);
}

static bool environment(unsigned cmd, void *data)
{
    OEARMSX2Core *core = active;
    switch (cmd) {
        case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
            if (!core) return false;
            *(const char **)data = (const char *)core->_systemPath.bytes;
            return true;
        case RETRO_ENVIRONMENT_GET_LOG_INTERFACE:
            ((struct retro_log_callback *)data)->log = logMessage;
            return true;
        case RETRO_ENVIRONMENT_GET_RUMBLE_INTERFACE:
            return OEGetRumbleInterface(core, data);
        case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT:
            return *(enum retro_pixel_format *)data == RETRO_PIXEL_FORMAT_XRGB8888;
        case RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO: {
            const struct retro_system_av_info *av = (const struct retro_system_av_info *)data;
            if (core && av->timing.fps > 1) core->_fps = av->timing.fps;
            return true;
        }
        case RETRO_ENVIRONMENT_SET_GEOMETRY:
            return true;
        // No Vulkan or GL context here: the core falls back to the Metal target.
        case RETRO_ENVIRONMENT_SET_HW_RENDER:
        case RETRO_ENVIRONMENT_GET_PREFERRED_HW_RENDER:
        default:
            return false;
    }
}

static void video(const void *, unsigned, unsigned, size_t) {}

static size_t audio(const int16_t *samples, size_t frames)
{
    [[active audioBufferAtIndex:0] write:samples maxLength:frames * 4];
    return frames;
}

static void sample(int16_t left, int16_t right)
{
    int16_t pair[] = {left, right};
    audio(pair, 1);
}

static void pollInput(void) {}

static int16_t input(unsigned port, unsigned device, unsigned index, unsigned id)
{
    OEARMSX2Core *core = active;
    if (!core || port >= 2) return 0;
    if (device == RETRO_DEVICE_JOYPAD && id < 16) return core->_buttons[port][id];
    if (device == RETRO_DEVICE_ANALOG && index < 2 && id < 2) {
        // OpenEmu reports up, down, left, right separately for each stick.
        int offset = index * 4 + (id == RETRO_DEVICE_ID_ANALOG_X ? 2 : 0);
        return core->_axes[port][offset + 1] - core->_axes[port][offset];
    }
    return 0;
}

// VMBootResult::BIOSNotFound, from armsx2_boot_status.
static const int BootBIOSNotFound = 3;

static NSError *coreError(NSInteger code, NSString *reason)
{
    return [NSError errorWithDomain:OEGameCoreErrorDomain code:code
                           userInfo:reason ? @{NSLocalizedFailureReasonErrorKey: reason} : nil];
}

static NSData *pathBytes(NSString *path)
{
    const char *bytes = path.fileSystemRepresentation;
    return [NSData dataWithBytes:bytes length:strlen(bytes) + 1];
}

@implementation OEARMSX2Core

- (BOOL)loadFileAtPath:(NSString *)path error:(NSError **)error
{
    if (active) {
        if (error) *error = coreError(OEGameCoreCouldNotStartCoreError, nil);
        return NO;
    }
    NSFileManager *fm = NSFileManager.defaultManager;

    // ARMSX2 keeps everything under <system>/pcsx2. Its bios folder is OpenEmu's BIOS folder, so
    // a PS2 BIOS imported into OpenEmu is found (the core boots the first valid image).
    NSString *root = [self.supportDirectoryPath stringByAppendingPathComponent:@"pcsx2"];
    if (![fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:error]) return NO;
    NSString *bios = [root stringByAppendingPathComponent:@"bios"];
    if (!OEEnsureSystemDirectory(bios, self.biosDirectoryPath, error)) return NO;
    _systemPath = pathBytes(self.supportDirectoryPath);

    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    MTLTextureDescriptor *desc = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                     width:Width height:Height
                                                                                 mipmapped:NO];
    desc.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    desc.storageMode = MTLStorageModePrivate;
    _target = [device newTextureWithDescriptor:desc];
    if (!_target) {
        if (error) *error = coreError(OEGameCoreCouldNotStartCoreError, @"Metal is not available.");
        return NO;
    }

    NSString *resources = [[NSBundle bundleForClass:self.class].resourcePath stringByAppendingPathComponent:@"resources"];
    armsx2_set_resources_path(resources.fileSystemRepresentation);
    armsx2_set_metal_target((__bridge void *)_target, Width, Height);

    active = self;
    retro_set_environment(environment);
    retro_set_video_refresh(video);
    retro_set_audio_sample(sample);
    retro_set_audio_sample_batch(audio);
    retro_set_input_poll(pollInput);
    retro_set_input_state(input);
    retro_init();
    // An empty path boots the BIOS with no disc (the smoke test uses it to reach the system menu).
    struct retro_game_info game = { .path = path.length ? path.fileSystemRepresentation : NULL };
    if (!retro_load_game(&game)) {
        retro_deinit();
        armsx2_set_metal_target(NULL, 0, 0);
        active = nil;
        if (error) *error = coreError(OEGameCoreCouldNotLoadROMError,
            @"Check that a PlayStation 2 BIOS is in OpenEmu's BIOS folder.");
        return NO;
    }
    // The VM boots on ARMSX2's CPU thread after retro_load_game returns. Wait for the result so a
    // missing BIOS or an unreadable disc is reported here instead of showing a black screen. The boot
    // only needs the CPU thread, so a few seconds is plenty; past that, carry on and let it finish.
    char reason[512] = "";
    int status = -1;
    for (int waited = 0; waited < 10000 && (status = armsx2_boot_status(reason, sizeof reason)) < 0; waited += 10)
        usleep(10000);
    if (status > 0) {
        retro_unload_game();
        retro_deinit();
        armsx2_set_metal_target(NULL, 0, 0);
        active = nil;
        NSString *why = status == BootBIOSNotFound
            ? @"OpenEmu has no PlayStation 2 BIOS. Drag a PS2 BIOS file (a 4 MB dump from your own console) "
              @"onto the OpenEmu window to add it, then start the game again."
            : (reason[0] ? @(reason) : @"The game could not be started.");
        if (error) *error = coreError(OEGameCoreCouldNotLoadROMError, why);
        return NO;
    }
    _loaded = true;
    for (unsigned i = 0; i < 2; i++)
        retro_set_controller_port_device(i, RETRO_DEVICE_JOYPAD);
    struct retro_system_av_info av;
    retro_get_system_av_info(&av);
    _fps = av.timing.fps;
    return YES;
}

- (void)executeFrame { retro_run(); }
- (void)resetEmulation
{
    retro_reset();
    OEStopRumble();
}
- (void)stopEmulation
{
    if (_loaded) {
        OEStopRumble();
        retro_unload_game();
        retro_deinit();
        active = nil;
        _loaded = false;
    }
    [super stopEmulation];
}

- (NSTimeInterval)frameInterval { return _fps ?: 59.94; }
- (double)audioSampleRate { return 48000; }
- (NSUInteger)channelCount { return 2; }

// Video: Metal, into _target.
- (OEGameCoreRendering)gameCoreRendering { return OEGameCoreRenderingMetal2; }
- (void)createMetalTextureWithDevice:(id<MTLDevice>)device {}
- (id<MTLTexture>)metalTexture { return _target; }
- (OEIntSize)bufferSize { return OEIntSizeMake(Width, Height); }
- (OEIntRect)screenRect { return OEIntRectMake(0, 0, Width, Height); }
- (OEIntSize)aspectSize { return OEIntSizeMake(4, 3); }
- (GLenum)pixelFormat { return GL_BGRA; }
- (GLenum)pixelType { return GL_UNSIGNED_INT_8_8_8_8_REV; }
- (NSInteger)bytesPerRow { return Width * 4; }

// Save states
- (void)saveStateToFileAtPath:(NSString *)path completionHandler:(void (^)(BOOL, NSError *))block
{
    NSMutableData *state = [NSMutableData dataWithLength:retro_serialize_size()];
    NSError *error = nil;
    BOOL ok = state.length && retro_serialize(state.mutableBytes, state.length) &&
              [state writeToFile:path options:NSDataWritingAtomic error:&error];
    if (!ok && !error) error = coreError(OEGameCoreCouldNotSaveStateError, nil);
    block(ok, error);
}

- (void)loadStateFromFileAtPath:(NSString *)path completionHandler:(void (^)(BOOL, NSError *))block
{
    NSError *error = nil;
    NSData *state = [NSData dataWithContentsOfFile:path options:0 error:&error];
    BOOL ok = state.length && retro_unserialize(state.bytes, state.length);
    if (ok) OEStopRumble();
    if (!ok && !error) error = coreError(OEGameCoreCouldNotLoadStateError, nil);
    block(ok, error);
}

// Input
- (void)setButton:(OEPS2Button)button player:(NSUInteger)player pressed:(BOOL)pressed
{
    static const unsigned map[] = {
        RETRO_DEVICE_ID_JOYPAD_UP, RETRO_DEVICE_ID_JOYPAD_DOWN,
        RETRO_DEVICE_ID_JOYPAD_LEFT, RETRO_DEVICE_ID_JOYPAD_RIGHT,
        RETRO_DEVICE_ID_JOYPAD_X, RETRO_DEVICE_ID_JOYPAD_A,
        RETRO_DEVICE_ID_JOYPAD_B, RETRO_DEVICE_ID_JOYPAD_Y,
        RETRO_DEVICE_ID_JOYPAD_L, RETRO_DEVICE_ID_JOYPAD_L2, RETRO_DEVICE_ID_JOYPAD_L3,
        RETRO_DEVICE_ID_JOYPAD_R, RETRO_DEVICE_ID_JOYPAD_R2, RETRO_DEVICE_ID_JOYPAD_R3,
        RETRO_DEVICE_ID_JOYPAD_START, RETRO_DEVICE_ID_JOYPAD_SELECT
    };
    NSUInteger port = player - 1;
    if (port >= 2) return;
    if ((unsigned)button < sizeof(map) / sizeof(map[0])) _buttons[port][map[button]] = pressed;
}

- (oneway void)didPushPS2Button:(OEPS2Button)b forPlayer:(NSUInteger)p
{ [self setButton:b player:p pressed:YES]; }
- (oneway void)didReleasePS2Button:(OEPS2Button)b forPlayer:(NSUInteger)p
{ [self setButton:b player:p pressed:NO]; }
- (oneway void)didMovePS2JoystickDirection:(OEPS2Button)b withValue:(CGFloat)v forPlayer:(NSUInteger)p
{
    if (p - 1 < 2 && b >= OEPS2LeftAnalogUp && b < OEPS2ButtonCount)
        _axes[p - 1][b - OEPS2LeftAnalogUp] = MAX(0, MIN(v, 1)) * INT16_MAX;
}

@end
