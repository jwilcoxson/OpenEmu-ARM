// SPDX-License-Identifier: GPL-2.0-or-later
#import <Cocoa/Cocoa.h>
#import <OpenEmuBase/OEGameCore.h>
#import <OpenEmuBase/OERingBuffer.h>
#import <OpenGL/gl.h>
#import "OEPSXSystemResponderClient.h"
#include "libretro.h"
#import "../Libretro/Rumble.h"

// OpenEmu hosts one game per helper process. Libretro callbacks have no context.
enum { Width = 1024, Height = 512 };
OE_EXPORTED_CLASS
@interface OEPCSXReARMedCore : OEGameCore <OEPSXSystemResponderClient> {
@public
    uint32_t *_pixels;
    NSMutableData *_fallback;
    OEIntSize _size;
    int16_t _buttons[2][16], _axes[2][8];
    bool _analog[2], _loaded;
    struct retro_disk_control_callback _disk;
    NSData *_biosPath, *_savePath;
    double _fps;
}
@end

static __weak OEPCSXReARMedCore *active;

static bool environment(unsigned cmd, void *data)
{
    OEPCSXReARMedCore *core = active;
    if (!core) return false;
    switch (cmd) {
        case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
            *(const char **)data = core->_biosPath.bytes;
            return true;
        case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
            *(const char **)data = core->_savePath.bytes;
            return true;
        case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT:
            return *(enum retro_pixel_format *)data == RETRO_PIXEL_FORMAT_XRGB8888;
        case RETRO_ENVIRONMENT_GET_RUMBLE_INTERFACE:
            return OEGetRumbleInterface(core, data);
        case RETRO_ENVIRONMENT_GET_CAN_DUPE:
            *(bool *)data = true;
            return true;
        case RETRO_ENVIRONMENT_SET_DISK_CONTROL_INTERFACE:
            core->_disk = *(struct retro_disk_control_callback *)data;
            return true;
        case RETRO_ENVIRONMENT_GET_VARIABLE: {
            struct retro_variable *var = data;
            if (!strcmp(var->key, "pcsx_rearmed_rgb32_output")) var->value = "enabled";
            else if (!strcmp(var->key, "pcsx_rearmed_region")) var->value = "auto";
            else if (!strcmp(var->key, "pcsx_rearmed_memcard1") ||
                     !strcmp(var->key, "pcsx_rearmed_memcard2")) var->value = "shared";
            else return false;
            return true;
        }
        default: return false;
    }
}

static void video(const void *frame, unsigned w, unsigned h, size_t pitch)
{
    OEPCSXReARMedCore *core = active;
    if (!core || !core->_pixels || !frame || !w || !h || w > Width || h > Height || pitch < w * 4) return;
    for (unsigned y = 0; y < h; y++)
        memcpy(core->_pixels + y * Width, (const uint8_t *)frame + y * pitch, w * 4);
    core->_size = OEIntSizeMake(w, h);
}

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
    OEPCSXReARMedCore *core = active;
    if (!core || port >= 2) return 0;
    if (device == RETRO_DEVICE_JOYPAD && id < 16) return core->_buttons[port][id];
    if (device == RETRO_DEVICE_ANALOG && index < 2 && id < 2) {
        // OpenEmu reports up, down, left, right independently for each stick.
        int offset = index * 4 + (id == RETRO_DEVICE_ID_ANALOG_X ? 2 : 0);
        return core->_axes[port][offset + 1] - core->_axes[port][offset];
    }
    return 0;
}

static NSError *coreError(NSInteger code)
{
    return [NSError errorWithDomain:OEGameCoreErrorDomain code:code userInfo:nil];
}

static NSData *pathBytes(NSString *path)
{
    const char *bytes = path.fileSystemRepresentation;
    return [NSData dataWithBytes:bytes length:strlen(bytes) + 1];
}

@implementation OEPCSXReARMedCore
- (BOOL)loadFileAtPath:(NSString *)path error:(NSError **)error
{
    if (active) {
        if (error) *error = coreError(OEGameCoreCouldNotStartCoreError);
        return NO;
    }
    NSString *save = self.batterySavesDirectoryPath;
    if (![NSFileManager.defaultManager createDirectoryAtPath:save withIntermediateDirectories:YES
                                                 attributes:nil error:error]) return NO;
    _savePath = pathBytes(save);
    _biosPath = pathBytes(self.biosDirectoryPath);
    _size = OEIntSizeMake(320, 240);
    active = self;
    retro_set_environment(environment);
    retro_set_video_refresh(video);
    retro_set_audio_sample(sample);
    retro_set_audio_sample_batch(audio);
    retro_set_input_poll(pollInput);
    retro_set_input_state(input);
    retro_init();
    struct retro_game_info game = { .path = path.fileSystemRepresentation };
    if (!retro_load_game(&game)) {
        retro_deinit();
        active = nil;
        if (error) *error = coreError(OEGameCoreCouldNotLoadROMError);
        return NO;
    }
    _loaded = true;
    // Start as a DualShock so analog-only games work; Analog Mode toggles back to digital.
    for (unsigned i = 0; i < 2; i++) {
        _analog[i] = true;
        retro_set_controller_port_device(i, RETRO_DEVICE_SUBCLASS(RETRO_DEVICE_ANALOG, 1));
    }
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

- (NSTimeInterval)frameInterval { return _fps ?: 60; }
- (double)audioSampleRate { return 44100; }
- (NSUInteger)channelCount { return 2; }
- (const void *)getVideoBufferWithHint:(void *)hint
{
    if (hint) _pixels = hint;
    else if (!_pixels) {
        _fallback = [NSMutableData dataWithLength:Width * Height * sizeof(uint32_t)];
        _pixels = _fallback.mutableBytes;
    }
    return _pixels;
}
- (OEIntSize)bufferSize { return OEIntSizeMake(Width, Height); }
- (OEIntSize)aspectSize { return OEIntSizeMake(4, 3); }
- (OEIntRect)screenRect { return OEIntRectMake(0, 0, _size.width, _size.height); }
- (GLenum)pixelFormat { return GL_BGRA; }
- (GLenum)pixelType { return GL_UNSIGNED_INT_8_8_8_8_REV; }

- (NSUInteger)discCount { return _disk.get_num_images ? MAX(1, _disk.get_num_images()) : 1; }
- (void)setDisc:(NSUInteger)number
{
    if (!_disk.set_eject_state || !_disk.set_image_index || !number || number > self.discCount) return;
    if (_disk.set_eject_state(true)) {
        _disk.set_image_index((unsigned)number - 1);
        _disk.set_eject_state(false);
    }
}

- (NSData *)serializeStateWithError:(NSError **)error
{
    NSMutableData *state = [NSMutableData dataWithLength:retro_serialize_size()];
    if (retro_serialize(state.mutableBytes, state.length)) return state;
    if (error) *error = coreError(OEGameCoreCouldNotSaveStateError);
    return nil;
}

- (BOOL)deserializeState:(NSData *)state withError:(NSError **)error
{
    if (state.length == retro_serialize_size() && retro_unserialize(state.bytes, state.length)) {
        OEStopRumble();
        return YES;
    }
    if (error) *error = coreError(OEGameCoreCouldNotLoadStateError);
    return NO;
}

- (void)saveStateToFileAtPath:(NSString *)path completionHandler:(void (^)(BOOL, NSError *))block
{
    NSError *error = nil;
    NSData *state = [self serializeStateWithError:&error];
    BOOL ok = [state writeToFile:path options:NSDataWritingAtomic error:&error];
    block(ok, error);
}

- (void)loadStateFromFileAtPath:(NSString *)path completionHandler:(void (^)(BOOL, NSError *))block
{
    NSError *error = nil;
    NSData *state = [NSData dataWithContentsOfFile:path options:0 error:&error];
    BOOL ok = state && [self deserializeState:state withError:&error];
    block(ok, error);
}

- (void)setButton:(OEPSXButton)button player:(NSUInteger)player pressed:(BOOL)pressed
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
    if ((unsigned)button < sizeof(map)/sizeof(map[0])) _buttons[port][map[button]] = pressed;
    if (button == OEPSXButtonAnalogMode && pressed) {
        _analog[port] = !_analog[port];
        retro_set_controller_port_device((unsigned)port, _analog[port]
            ? RETRO_DEVICE_SUBCLASS(RETRO_DEVICE_ANALOG, 1) : RETRO_DEVICE_JOYPAD);
    }
}

- (oneway void)didPushPSXButton:(OEPSXButton)b forPlayer:(NSUInteger)p
{ [self setButton:b player:p pressed:YES]; }
- (oneway void)didReleasePSXButton:(OEPSXButton)b forPlayer:(NSUInteger)p
{ [self setButton:b player:p pressed:NO]; }
- (oneway void)didMovePSXJoystickDirection:(OEPSXButton)b withValue:(CGFloat)v forPlayer:(NSUInteger)p
{
    if (p - 1 < 2 && b >= OEPSXLeftAnalogUp && b < OEPSXButtonCount)
        _axes[p - 1][b - OEPSXLeftAnalogUp] = MAX(0, MIN(v, 1)) * INT16_MAX;
}

// Only gamepads are connected.
- (oneway void)mouseMovedAtPoint:(OEIntPoint)p {}
- (oneway void)leftMouseDownAtPoint:(OEIntPoint)p {}
- (oneway void)leftMouseUp {}
- (oneway void)rightMouseDownAtPoint:(OEIntPoint)p {}
- (oneway void)rightMouseUp {}
@end
