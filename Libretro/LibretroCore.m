// SPDX-License-Identifier: GPL-3.0-or-later
#import "LibretroCore.h"
#import "Rumble.h"
#import <OpenEmuBase/OERingBuffer.h>
#import <OpenGL/gl3.h>
#include <dlfcn.h>

// OpenEmu hosts one game per helper process, and libretro callbacks carry no context.
static __weak OELibretroCore *active;

@interface OELibretroCore () {
@public
    // Software video: the latest frame, XRGB8888, bufferSize wide.
    uint32_t *_pixels;
    NSMutableData *_fallback;
    enum retro_pixel_format _format;
    // OpenGL video
    struct retro_hw_render_callback _hw;
    bool _wantsGL, _contextReady;
    // Frame geometry
    OEIntSize _max, _size;
    double _aspect, _fps, _sampleRate;
    // Audio rate adaption (writeAdapted): the smoothed fill level, position between frames, last frames.
    double _audioFill, _audioPhase;
    float _audioHistory[4][2];
    // Input
    int16_t _buttons[OELibretroPorts][16];
    int16_t _axes[OELibretroPorts][2][2][2];   // [port][stick][x, y][negative, positive]
    int16_t _triggers[OELibretroPorts][16];
    int16_t _pointerX, _pointerY, _pointerPressed, _gunReload;
    // Paths, kept alive for the core
    NSData *_systemPath, *_savePath;
    NSMutableDictionary<NSString *, NSData *> *_options;
    NSString *_sramPath;
    struct retro_disk_control_callback _disk;
    bool _loaded;
    // Frames the core delivered, logged at stop when OE_LIBRETRO_TRACE is set.
    unsigned long _hwFrames, _swFrames, _dupFrames;
}
@end

static NSData *pathBytes(NSString *path)
{
    const char *bytes = path.fileSystemRepresentation;
    return [NSData dataWithBytes:bytes length:strlen(bytes) + 1];
}

static NSError *coreError(NSInteger code, NSString *_Nullable reason)
{
    return [NSError errorWithDomain:OEGameCoreErrorDomain code:code
                           userInfo:reason ? @{NSLocalizedFailureReasonErrorKey: reason} : nil];
}

static void logMessage(enum retro_log_level level, const char *fmt, ...)
{
    if (level < RETRO_LOG_WARN) return;
    va_list args;
    va_start(args, fmt);
    NSString *message = [[NSString alloc] initWithFormat:@(fmt) arguments:args];
    va_end(args);
    NSLog(@"[%@] %@", NSStringFromClass(active.class) ?: @"libretro",
          [message stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet]);
}

static uintptr_t currentFramebuffer(void)
{
    id fbo = active.renderDelegate.presentationFramebuffer;
    return [fbo respondsToSelector:@selector(unsignedIntValue)] ? [fbo unsignedIntValue] : 0;
}

static retro_proc_address_t procAddress(const char *symbol)
{
    return (retro_proc_address_t)dlsym(RTLD_DEFAULT, symbol);
}

static void applyGeometry(OELibretroCore *core, const struct retro_game_geometry *g)
{
    if (g->base_width && g->base_height)
        core->_size = OEIntSizeMake(MIN(g->base_width, core->_max.width), MIN(g->base_height, core->_max.height));
    core->_aspect = g->aspect_ratio > 0 ? g->aspect_ratio : (double)g->base_width / MAX(1u, g->base_height);
}

static bool environment(unsigned cmd, void *data)
{
    OELibretroCore *core = active;
    if (!core) return false;
    switch (cmd & ~RETRO_ENVIRONMENT_EXPERIMENTAL) {
        case RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY:
            *(const char **)data = core->_systemPath.bytes;
            return true;
        case RETRO_ENVIRONMENT_GET_SAVE_DIRECTORY:
            *(const char **)data = core->_savePath.bytes;
            return true;
        case RETRO_ENVIRONMENT_GET_CORE_ASSETS_DIRECTORY:
            *(const char **)data = core->_systemPath.bytes;
            return true;
        case RETRO_ENVIRONMENT_GET_LOG_INTERFACE:
            ((struct retro_log_callback *)data)->log = logMessage;
            return true;
        case RETRO_ENVIRONMENT_GET_RUMBLE_INTERFACE:
            return OEGetRumbleInterface(active, data);
        case RETRO_ENVIRONMENT_GET_CAN_DUPE:
            *(bool *)data = true;
            return true;
        case RETRO_ENVIRONMENT_SET_PIXEL_FORMAT: {
            enum retro_pixel_format format = *(enum retro_pixel_format *)data;
            if (format != RETRO_PIXEL_FORMAT_XRGB8888 && format != RETRO_PIXEL_FORMAT_RGB565) return false;
            core->_format = format;
            return true;
        }
        case RETRO_ENVIRONMENT_GET_PREFERRED_HW_RENDER:
            if (![[core class] usesOpenGL]) return false;
            *(unsigned *)data = RETRO_HW_CONTEXT_OPENGL_CORE;
            return true;
        case RETRO_ENVIRONMENT_SET_HW_RENDER: {
            struct retro_hw_render_callback *hw = data;
            // OpenEmu gives cores a 3.2 core profile context, which macOS makes 4.1.
            if (![[core class] usesOpenGL] || hw->context_type != RETRO_HW_CONTEXT_OPENGL_CORE) return false;
            if (hw->version_major > 4 || (hw->version_major == 4 && hw->version_minor > 1)) return false;
            hw->get_current_framebuffer = currentFramebuffer;
            hw->get_proc_address = procAddress;
            core->_hw = *hw;
            core->_wantsGL = true;
            return true;
        }
        case RETRO_ENVIRONMENT_SET_GEOMETRY:
            applyGeometry(core, data);
            return true;
        case RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO: {
            const struct retro_system_av_info *av = data;
            applyGeometry(core, &av->geometry);
            if (av->timing.fps > 1) core->_fps = av->timing.fps;
            return true;
        }
        case RETRO_ENVIRONMENT_GET_VARIABLE: {
            struct retro_variable *var = data;
            NSData *value = core->_options[@(var->key)];
            var->value = value.bytes;
            return value != nil;
        }
        case RETRO_ENVIRONMENT_GET_VARIABLE_UPDATE:
            *(bool *)data = false;
            return true;
        case RETRO_ENVIRONMENT_GET_CORE_OPTIONS_VERSION:
            *(unsigned *)data = 0;   // plain retro_variable options, set through GET_VARIABLE
            return true;
        case RETRO_ENVIRONMENT_SET_VARIABLES:
        case RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME:
        case RETRO_ENVIRONMENT_SET_CONTROLLER_INFO:
        case RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS:
        case RETRO_ENVIRONMENT_SET_MEMORY_MAPS:
        case RETRO_ENVIRONMENT_SET_PERFORMANCE_LEVEL:
        case RETRO_ENVIRONMENT_SET_SUBSYSTEM_INFO:
        case RETRO_ENVIRONMENT_SET_SERIALIZATION_QUIRKS:
        case RETRO_ENVIRONMENT_SET_CONTENT_INFO_OVERRIDE:
            return true;
        case RETRO_ENVIRONMENT_SET_DISK_CONTROL_INTERFACE:
            core->_disk = *(struct retro_disk_control_callback *)data;
            return true;
        case RETRO_ENVIRONMENT_GET_DISK_CONTROL_INTERFACE_VERSION:
            *(unsigned *)data = 0;
            return true;
        case RETRO_ENVIRONMENT_GET_INPUT_BITMASKS:
            return true;
        case RETRO_ENVIRONMENT_GET_LANGUAGE:
            *(unsigned *)data = RETRO_LANGUAGE_ENGLISH;
            return true;
        case RETRO_ENVIRONMENT_GET_AUDIO_VIDEO_ENABLE:
            *(int *)data = 3;   // video and audio
            return true;
        default:
            return false;
    }
}

static void video(const void *frame, unsigned w, unsigned h, size_t pitch)
{
    OELibretroCore *core = active;
    if (!core) return;
    if (!frame || !w || !h) { core->_dupFrames++; return; }   // NULL repeats the last frame
    if (frame == RETRO_HW_FRAME_BUFFER_VALID) core->_hwFrames++; else core->_swFrames++;
    w = MIN(w, (unsigned)core->_max.width);
    h = MIN(h, (unsigned)core->_max.height);
    core->_size = OEIntSizeMake(w, h);
    if (frame == RETRO_HW_FRAME_BUFFER_VALID || !core->_pixels) return;
    if (pitch < w * (core->_format == RETRO_PIXEL_FORMAT_XRGB8888 ? 4u : 2u)) return;
    uint32_t *out = core->_pixels;
    const size_t stride = core->_max.width;
    if (core->_format == RETRO_PIXEL_FORMAT_XRGB8888) {
        for (unsigned y = 0; y < h; y++)
            memcpy(out + y * stride, (const uint8_t *)frame + y * pitch, w * 4);
    } else {
        const bool rgb565 = core->_format == RETRO_PIXEL_FORMAT_RGB565;
        for (unsigned y = 0; y < h; y++) {
            const uint16_t *row = (const uint16_t *)((const uint8_t *)frame + y * pitch);
            for (unsigned x = 0; x < w; x++) {
                uint16_t p = row[x];
                uint32_t r, g, b = p & 0x1f;
                if (rgb565) { r = p >> 11 & 0x1f; g = p >> 5 & 0x3f; g = g << 2 | g >> 4; }
                else        { r = p >> 10 & 0x1f; g = p >> 5 & 0x1f; g = g << 3 | g >> 2; }
                out[y * stride + x] = (r << 3 | r >> 2) << 16 | g << 8 | (b << 3 | b >> 2);
            }
        }
    }
}

// Cores make a fixed amount of audio per frame, but the sound card's clock differs a little from the
// one frames are timed by, so OpenEmu's buffer slowly runs dry (or over) and the sound breaks up.
// Stretch the audio by up to 0.5%, too little to hear, to hold the buffer half full.
static void writeAdapted(OELibretroCore *core, const int16_t *samples, size_t frames)
{
    OERingBuffer *ring = (OERingBuffer *)[core audioBufferAtIndex:0];
    double half = ring.length / 2.0, fill = (double)ring.availableBytes / half - 1;
    core->_audioFill += (fill - core->_audioFill) * 0.02;   // smooth over the reads' and writes' steps
    double step = 1 + MAX(-1, MIN(core->_audioFill * 2, 1)) * 0.005;

    int16_t out[2 * 512];
    size_t count = 0;
    for (size_t i = 0; i < frames; i++) {
        float (*h)[2] = core->_audioHistory;
        memmove(h, h + 1, 3 * sizeof(*h));
        h[3][0] = samples[i * 2];
        h[3][1] = samples[i * 2 + 1];
        // Cubic (Catmull-Rom) interpolation between the middle two of the last four frames.
        for (; core->_audioPhase < 1; core->_audioPhase += step) {
            float t = core->_audioPhase;
            for (int c = 0; c < 2; c++) {
                float a = h[0][c], b = h[1][c], d = h[2][c], e = h[3][c];
                float v = b + 0.5f * t * (d - a + t * (2 * a - 5 * b + 4 * d - e + t * (3 * (b - d) + e - a)));
                out[count * 2 + c] = (int16_t)lrintf(MAX(INT16_MIN, MIN(v, INT16_MAX)));
            }
            if (++count == 512) {
                [ring write:out maxLength:count * 4];
                count = 0;
            }
        }
        core->_audioPhase -= 1;
    }
    if (count) [ring write:out maxLength:count * 4];
}

static size_t audio(const int16_t *samples, size_t frames)
{
    if ([[active class] adaptsAudioRate]) writeAdapted(active, samples, frames);
    else [[active audioBufferAtIndex:0] write:samples maxLength:frames * 4];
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
    OELibretroCore *core = active;
    if (!core || port >= OELibretroPorts) return 0;
    switch (device & RETRO_DEVICE_MASK) {
        case RETRO_DEVICE_JOYPAD:
            if (id == RETRO_DEVICE_ID_JOYPAD_MASK) {
                int16_t mask = 0;
                for (unsigned i = 0; i < 16; i++) if (core->_buttons[port][i]) mask |= 1 << i;
                return mask;
            }
            return id < 16 ? core->_buttons[port][id] : 0;
        case RETRO_DEVICE_ANALOG:
            if (index == RETRO_DEVICE_INDEX_ANALOG_BUTTON)
                return id < 16 ? (core->_triggers[port][id] ?: core->_buttons[port][id] * INT16_MAX) : 0;
            if (index < 2 && id < 2)
                return core->_axes[port][index][id][1] - core->_axes[port][index][id][0];
            return 0;
        case RETRO_DEVICE_POINTER:
            if (port != 0 || index != 0) return 0;
            if (id == RETRO_DEVICE_ID_POINTER_X) return core->_pointerX;
            if (id == RETRO_DEVICE_ID_POINTER_Y) return core->_pointerY;
            if (id == RETRO_DEVICE_ID_POINTER_PRESSED) return core->_pointerPressed;
            return 0;
        case RETRO_DEVICE_LIGHTGUN:   // aimed with the pointer, on the first port
            if (port != 0) return 0;
            if (id == RETRO_DEVICE_ID_LIGHTGUN_SCREEN_X) return core->_pointerX;
            if (id == RETRO_DEVICE_ID_LIGHTGUN_SCREEN_Y) return core->_pointerY;
            if (id == RETRO_DEVICE_ID_LIGHTGUN_TRIGGER) return core->_pointerPressed;
            if (id == RETRO_DEVICE_ID_LIGHTGUN_RELOAD) return core->_gunReload;
            if (id == RETRO_DEVICE_ID_LIGHTGUN_START) return core->_buttons[0][RETRO_DEVICE_ID_JOYPAD_START];
            return 0;
        default:
            return 0;
    }
}

@implementation OELibretroCore

+ (BOOL)usesOpenGL { return NO; }
+ (NSDictionary<NSString *, NSString *> *)coreOptions { return @{}; }
+ (BOOL)adaptsAudioRate { return NO; }
+ (OEIntSize)minimumBufferSize { return OEIntSizeMake(0, 0); }
- (NSDictionary<NSString *, NSString *> *)gameOptions { return @{}; }
- (NSString *)prepareSystemDirectoryWithError:(NSError **)error
{
    NSString *path = self.biosDirectoryPath;
    if (![NSFileManager.defaultManager createDirectoryAtPath:path withIntermediateDirectories:YES
                                                 attributes:nil error:error]) return nil;
    return path;
}
- (void)didLoadGame {}

- (BOOL)loadFileAtPath:(NSString *)path error:(NSError **)error
{
    if (active) {
        if (error) *error = coreError(OEGameCoreCouldNotStartCoreError, nil);
        return NO;
    }
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *saves = self.batterySavesDirectoryPath;
    if (![fm createDirectoryAtPath:saves withIntermediateDirectories:YES attributes:nil error:error]) return NO;
    NSString *system = [self prepareSystemDirectoryWithError:error];
    if (!system) return NO;
    _savePath = pathBytes(saves);
    _systemPath = pathBytes(system);
    _sramPath = [saves stringByAppendingPathComponent:
                 [path.lastPathComponent.stringByDeletingPathExtension stringByAppendingPathExtension:@"srm"]];
    _options = [NSMutableDictionary dictionary];
    NSMutableDictionary<NSString *, NSString *> *options = [[[self class] coreOptions] mutableCopy];
    [options addEntriesFromDictionary:[self gameOptions]];
    // OE_LIBRETRO_OPTIONS="key=value,key=value" overrides options, for testing.
    for (NSString *pair in [@(getenv("OE_LIBRETRO_OPTIONS") ?: "") componentsSeparatedByString:@","]) {
        NSRange eq = [pair rangeOfString:@"="];
        if (eq.location != NSNotFound) options[[pair substringToIndex:eq.location]] = [pair substringFromIndex:eq.location + 1];
    }
    [options enumerateKeysAndObjectsUsingBlock:^(NSString *key, NSString *value, BOOL *stop) {
        self->_options[key] = [NSData dataWithBytes:value.UTF8String length:strlen(value.UTF8String) + 1];
    }];
    _format = RETRO_PIXEL_FORMAT_0RGB1555;

    active = self;
    // Only the environment callback must precede retro_init (Mesen needs the rest after it).
    retro_set_environment(environment);
    retro_init();
    retro_set_video_refresh(video);
    retro_set_audio_sample(sample);
    retro_set_audio_sample_batch(audio);
    retro_set_input_poll(pollInput);
    retro_set_input_state(input);

    struct retro_system_info info = {0};
    retro_get_system_info(&info);
    // Cores that need the file's bytes get them; the rest read the path themselves.
    NSData *bytes = nil;
    if (!info.need_fullpath) {
        bytes = [NSData dataWithContentsOfFile:path options:NSDataReadingMappedIfSafe error:error];
        if (!bytes) { retro_deinit(); active = nil; return NO; }
    }
    struct retro_game_info game = { .path = path.fileSystemRepresentation, .data = bytes.bytes, .size = bytes.length };
    if (!retro_load_game(&game)) {
        retro_deinit();
        active = nil;
        if (error) *error = coreError(OEGameCoreCouldNotLoadROMError, nil);
        return NO;
    }
    if ([[self class] usesOpenGL] && !_wantsGL) {
        retro_unload_game();
        retro_deinit();
        active = nil;
        if (error) *error = coreError(OEGameCoreCouldNotStartCoreError, @"The core could not use OpenGL.");
        return NO;
    }
    _loaded = true;

    struct retro_system_av_info av = {0};
    retro_get_system_av_info(&av);
    OEIntSize minimum = [[self class] minimumBufferSize];
    _max = OEIntSizeMake(MAX(minimum.width, (int)MAX(av.geometry.max_width, av.geometry.base_width)),
                         MAX(minimum.height, (int)MAX(av.geometry.max_height, av.geometry.base_height)));
    applyGeometry(self, &av.geometry);
    _fps = av.timing.fps > 1 ? av.timing.fps : 60;
    _sampleRate = av.timing.sample_rate > 0 ? av.timing.sample_rate : 44100;

    NSData *sram = [NSData dataWithContentsOfFile:_sramPath];
    size_t sramSize = retro_get_memory_size(RETRO_MEMORY_SAVE_RAM);
    void *sramData = retro_get_memory_data(RETRO_MEMORY_SAVE_RAM);
    if (sram && sramData && sramSize) memcpy(sramData, sram.bytes, MIN(sramSize, sram.length));

    [self didLoadGame];
    return YES;
}

- (void)writeSaveRAM
{
    size_t size = retro_get_memory_size(RETRO_MEMORY_SAVE_RAM);
    void *data = retro_get_memory_data(RETRO_MEMORY_SAVE_RAM);
    if (data && size) [[NSData dataWithBytes:data length:size] writeToFile:_sramPath atomically:YES];
}

- (void)executeFrame
{
    // OpenEmu makes its GL context current before each frame; the core sets up on the first one.
    if (_wantsGL && !_contextReady) {
        _contextReady = true;
        if (_hw.context_reset) _hw.context_reset();
    }
    retro_run();
}

- (void)resetEmulation
{
    retro_reset();
    OEStopRumble();
}

- (void)stopEmulation
{
    if (_loaded) {
        if (getenv("OE_LIBRETRO_TRACE"))
            NSLog(@"%@: %lu OpenGL frames, %lu software frames, %lu repeats; last %dx%d", self.class,
                  _hwFrames, _swFrames, _dupFrames, _size.width, _size.height);
        [self writeSaveRAM];
        OEStopRumble();
        if (_contextReady && _hw.context_destroy) _hw.context_destroy();
        retro_unload_game();
        retro_deinit();
        active = nil;
        _loaded = false;
    }
    [super stopEmulation];
}

- (NSTimeInterval)frameInterval { return _fps ?: 60; }
- (double)audioSampleRate { return _sampleRate ?: 44100; }
- (NSUInteger)channelCount { return 2; }

// Video
- (OEGameCoreRendering)gameCoreRendering
{
    return [[self class] usesOpenGL] ? OEGameCoreRenderingOpenGL3 : OEGameCoreRenderingBitmap;
}
- (const void *)getVideoBufferWithHint:(void *)hint
{
    if (hint) _pixels = hint;
    else if (!_pixels) {
        _fallback = [NSMutableData dataWithLength:(NSUInteger)_max.width * _max.height * 4];
        _pixels = _fallback.mutableBytes;
    }
    return _pixels;
}
- (OEIntSize)bufferSize { return _max; }
// GL frames start at the framebuffer's first row, which OpenEmu's flip shows at the bottom.
- (OEIntRect)screenRect { return OEIntRectMake(0, 0, _size.width, _size.height); }
- (OEIntSize)aspectSize
{
    double aspect = _aspect > 0 ? _aspect : 4.0 / 3.0;
    return OEIntSizeMake((int)lround(aspect * 1000), 1000);
}
- (GLenum)pixelFormat { return GL_BGRA; }
- (GLenum)pixelType { return GL_UNSIGNED_INT_8_8_8_8_REV; }
- (NSInteger)bytesPerRow { return _max.width * 4; }

// Discs
- (NSUInteger)discCount { return _disk.get_num_images ? MAX(1u, _disk.get_num_images()) : 1; }
- (void)setDisc:(NSUInteger)number
{
    if (!_disk.set_eject_state || !_disk.set_image_index || !number || number > self.discCount) return;
    if (_disk.set_eject_state(true)) {
        _disk.set_image_index((unsigned)number - 1);
        _disk.set_eject_state(false);
    }
}

// Save states
- (NSData *)serializeStateWithError:(NSError **)error
{
    size_t size = retro_serialize_size();
    NSMutableData *state = [NSMutableData dataWithLength:size];
    if (size && retro_serialize(state.mutableBytes, size)) return state;
    if (error) *error = coreError(OEGameCoreCouldNotSaveStateError, nil);
    return nil;
}

- (BOOL)deserializeState:(NSData *)state withError:(NSError **)error
{
    if (state.length && retro_unserialize(state.bytes, state.length)) {
        OEStopRumble();
        return YES;
    }
    if (error) *error = coreError(OEGameCoreCouldNotLoadStateError, nil);
    return NO;
}

- (void)saveStateToFileAtPath:(NSString *)path completionHandler:(void (^)(BOOL, NSError *))block
{
    NSError *error = nil;
    NSData *state = [self serializeStateWithError:&error];
    BOOL ok = state && [state writeToFile:path options:NSDataWritingAtomic error:&error];
    block(ok, error);
}

- (void)loadStateFromFileAtPath:(NSString *)path completionHandler:(void (^)(BOOL, NSError *))block
{
    NSError *error = nil;
    NSData *state = [NSData dataWithContentsOfFile:path options:0 error:&error];
    BOOL ok = state && [self deserializeState:state withError:&error];
    block(ok, error);
}

// Input
- (void)setRetroButton:(unsigned)button port:(NSUInteger)port pressed:(BOOL)pressed
{
    if (port < OELibretroPorts && button < 16) _buttons[port][button] = pressed;
}

- (void)setRetroAxis:(unsigned)axis index:(unsigned)index port:(NSUInteger)port positive:(BOOL)positive value:(CGFloat)value
{
    if (port < OELibretroPorts && index < 2 && axis < 2)
        _axes[port][index][axis][positive] = (int16_t)(MAX(0, MIN(value, 1)) * INT16_MAX);
}

- (void)setRetroTrigger:(unsigned)button port:(NSUInteger)port value:(CGFloat)value
{
    if (port < OELibretroPorts && button < 16) {
        _triggers[port][button] = (int16_t)(MAX(0, MIN(value, 1)) * INT16_MAX);
        _buttons[port][button] = value > 0.5;
    }
}

- (void)setPointer:(OEIntPoint)point pressed:(BOOL)pressed
{
    // Libretro pointers run from -0x7fff to 0x7fff across the frame.
    int w = MAX(1, _size.width), h = MAX(1, _size.height);
    _pointerX = (int16_t)MAX(-0x7fff, MIN(0x7fff, point.x * 0xfffe / w - 0x7fff));
    _pointerY = (int16_t)MAX(-0x7fff, MIN(0x7fff, point.y * 0xfffe / h - 0x7fff));
    _pointerPressed = pressed;
}

- (void)setGunReload:(BOOL)pressed { _gunReload = pressed; }

@end
