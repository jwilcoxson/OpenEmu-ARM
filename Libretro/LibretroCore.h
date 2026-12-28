// SPDX-License-Identifier: GPL-3.0-or-later
// Runs a libretro core inside OpenEmu. A core bundle links one libretro library and subclasses
// OELibretroCore with its controller mapping and options.
//
// Every bundle compiles its own copy of this class. The build gives it a unique name
// (-DOELibretroCore=OELibretroCore_<Core>), because the OpenEmu app loads all core bundles into one
// process and Objective-C class names are global.
#import <Cocoa/Cocoa.h>
#import <OpenEmuBase/OEGameCore.h>
#include "libretro.h"

NS_ASSUME_NONNULL_BEGIN

enum { OELibretroPorts = 12 };   // two Saturn 6Player Adaptors

OE_EXPORTED_CLASS
@interface OELibretroCore : OEGameCore

// For subclasses to override.
/// Renders with OpenGL into OpenEmu's framebuffer (RETRO_ENVIRONMENT_SET_HW_RENDER) instead of
/// handing over software frames.
@property (class, readonly) BOOL usesOpenGL;
/// Values for the core's options (retro_variable keys). Options left out keep the core's default.
@property (class, readonly) NSDictionary<NSString *, NSString *> *coreOptions;
/// Stretches the audio very slightly to follow the sound card's clock. Off by default.
@property (class, readonly) BOOL adaptsAudioRate;
/// Options for this game on top of coreOptions, asked before the core starts.
- (NSDictionary<NSString *, NSString *> *)gameOptions;
/// The largest frame the core draws, for cores that only report the size of the current one.
@property (class, readonly) OEIntSize minimumBufferSize;
/// The libretro system directory. Defaults to OpenEmu's BIOS folder.
- (nullable NSString *)prepareSystemDirectoryWithError:(NSError **)error;
/// Called after the game loads, for retro_set_controller_port_device and the like.
- (void)didLoadGame;

// For subclasses' input methods. port is 0-based.
- (void)setRetroButton:(unsigned)button port:(NSUInteger)port pressed:(BOOL)pressed;
/// One direction of an analog stick, value 0 to 1: index is RETRO_DEVICE_INDEX_ANALOG_LEFT/RIGHT,
/// axis is RETRO_DEVICE_ID_ANALOG_X/Y, positive is right or down.
- (void)setRetroAxis:(unsigned)axis index:(unsigned)index port:(NSUInteger)port positive:(BOOL)positive value:(CGFloat)value;
/// Analog triggers (RETRO_DEVICE_ID_JOYPAD_L2/R2 through RETRO_DEVICE_INDEX_ANALOG_BUTTON), value 0 to 1.
- (void)setRetroTrigger:(unsigned)button port:(NSUInteger)port value:(CGFloat)value;
/// A touch or pointer position in screen pixels (of the current frame), or released.
- (void)setPointer:(OEIntPoint)point pressed:(BOOL)pressed;
/// The light gun aims and shoots with the pointer; this is its off-screen shot.
- (void)setGunReload:(BOOL)pressed;

@end

NS_ASSUME_NONNULL_END
