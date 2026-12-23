// SPDX-License-Identifier: GPL-3.0-or-later
// Links LibretroCore to a libretro core that does nothing but rumble, and checks what reaches OpenEmu.
#import "LibretroCore.h"

static retro_environment_t environment;
static struct retro_rumble_interface rumble;

void retro_set_environment(retro_environment_t callback) { environment = callback; }
void retro_set_video_refresh(retro_video_refresh_t callback) {}
void retro_set_audio_sample(retro_audio_sample_t callback) {}
void retro_set_audio_sample_batch(retro_audio_sample_batch_t callback) {}
void retro_set_input_poll(retro_input_poll_t callback) {}
void retro_set_input_state(retro_input_state_t callback) {}
void retro_init(void) { environment(RETRO_ENVIRONMENT_GET_RUMBLE_INTERFACE, &rumble); }
void retro_deinit(void) {}
void retro_get_system_info(struct retro_system_info *info) { info->need_fullpath = true; }
void retro_get_system_av_info(struct retro_system_av_info *info)
{
    info->geometry.base_width = info->geometry.max_width = 4;
    info->geometry.base_height = info->geometry.max_height = 4;
}
bool retro_load_game(const struct retro_game_info *game) { return true; }
void retro_unload_game(void) {}
void retro_run(void) {}
void retro_reset(void) {}
size_t retro_get_memory_size(unsigned id) { return 0; }
void *retro_get_memory_data(unsigned id) { return NULL; }
size_t retro_serialize_size(void) { return 1; }
bool retro_serialize(void *data, size_t size) { return true; }
bool retro_unserialize(const void *data, size_t size) { return true; }

@interface RumbleOwner : NSObject
@property(copy) NSString *supportDirectoryPath, *biosDirectoryPath;
@end
@implementation RumbleOwner
@end

@interface RumbleDelegate : NSObject <OEGameCoreDelegate>
@property(readonly) NSMutableArray<NSString *> *calls;
@end
@implementation RumbleDelegate
- (instancetype)init
{
    if ((self = [super init])) _calls = [NSMutableArray array];
    return self;
}
- (void)gameCoreDidFinishFrameRefreshThread:(OEGameCore *)gameCore {}
- (void)gameCoreWillBeginFrame:(BOOL)isExecuting {}
- (void)gameCoreWillEndFrame:(BOOL)isExecuting {}
- (void)gameCore:(OEGameCore *)gameCore rumbleForPlayer:(NSUInteger)player strongIntensity:(float)strong weakIntensity:(float)weak
{
    [_calls addObject:[NSString stringWithFormat:@"%lu %.1f %.1f", player, strong, weak]];
}
@end

static void expect(RumbleDelegate *delegate, NSArray<NSString *> *calls, const char *what)
{
    if (![delegate.calls isEqual:calls]) {
        fprintf(stderr, "Rumble, %s: expected %s, got %s\n", what, calls.description.UTF8String, delegate.calls.description.UTF8String);
        exit(1);
    }
    [delegate.calls removeAllObjects];
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        NSString *folder = @(argv[1]);
        RumbleOwner *owner = [RumbleOwner new];
        owner.supportDirectoryPath = owner.biosDirectoryPath = folder;
        RumbleDelegate *delegate = [RumbleDelegate new];
        OELibretroCore *core = [OELibretroCore new];
        core.owner = (id)owner;
        core.delegate = delegate;
        NSError *error = nil;
        if (![core loadFileAtPath:[folder stringByAppendingPathComponent:@"game"] error:&error]) {
            fprintf(stderr, "Rumble: could not load: %s\n", error.description.UTF8String);
            return 1;
        }
        if (!rumble.set_rumble_state) { fprintf(stderr, "Rumble: no interface\n"); return 1; }

        rumble.set_rumble_state(0, RETRO_RUMBLE_STRONG, 0xffff);
        rumble.set_rumble_state(1, RETRO_RUMBLE_WEAK, 0xffff);
        expect(delegate, @[@"1 1.0 0.0", @"2 0.0 1.0"], "ports and motors");
        for (int frame = 0; frame < 100; frame++) rumble.set_rumble_state(0, RETRO_RUMBLE_STRONG, 0xffff);
        expect(delegate, @[], "repeated intensity");
        if (rumble.set_rumble_state(8, RETRO_RUMBLE_STRONG, 1)) { fprintf(stderr, "Rumble: accepted a bad port\n"); return 1; }
        [core resetEmulation];
        expect(delegate, @[@"1 0.0 0.0", @"2 0.0 0.0"], "reset");
        rumble.set_rumble_state(0, RETRO_RUMBLE_WEAK, 0xffff);
        [delegate.calls removeAllObjects];
        [core deserializeState:[NSData dataWithBytes:"" length:1] withError:nil];
        expect(delegate, @[@"1 0.0 0.0"], "loaded state");
        rumble.set_rumble_state(0, RETRO_RUMBLE_STRONG, 0xffff);
        [delegate.calls removeAllObjects];
        [core stopEmulation];
        expect(delegate, @[@"1 0.0 0.0"], "stop");
        puts("Rumble OK");
    }
}
